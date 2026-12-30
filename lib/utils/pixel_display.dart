import 'dart:async';

import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;

/// Only the Android window chooses a mode. The label remains compatible with
/// the displayMode preference and backups produced by 0.29.10.
final class DisplaySnapshot {
  DisplaySnapshot(Map<String, dynamic> data)
      : modes = (data['modes'] as List).cast<String>().toList(),
        selected = data['selected'] as String,
        active = data['active'] as String,
        available = data['available'] == true,
        actual = (data['actual'] as num).toDouble(),
        request = (data['request'] as num).toDouble(),
        preferred = data['preferred'] as int,
        reason = data['reason'] as String,
        writes = data['writes'] as int,
        duplicates = data['duplicates'] as int,
        changes = data['changes'] as int? ?? 0,
        dwell = _times(data['dwell']),
        scrollDwell = _times(data['scrollDwell']),
        lastScrollDwell = _times(data['lastScrollDwell']),
        scrollChanges = data['scrollChanges'] as int? ?? 0,
        lastScrollChanges = data['lastScrollChanges'] as int? ?? 0;

  static const auto = '#0 0x0 @ 0Hz';
  final List<String> modes;
  final String selected, active, reason;
  final double actual, request;
  final int preferred, writes, duplicates, changes;
  final Map<String, int> dwell, scrollDwell, lastScrollDwell;
  final int scrollChanges, lastScrollChanges;

  static Map<String, int> _times(Object? value) {
    if (value is! Map) return const {};
    final result = <int, int>{};
    for (final entry in value.entries) {
      final hz = entry.key, ms = entry.value;
      final rate = hz is String ? int.tryParse(hz) : null;
      if (rate != null && rate > 0 && ms is int && ms > 0) {
        result[rate] = ms;
      }
    }
    final rates = result.keys.toList()..sort((a, b) => b.compareTo(a));
    return {for (final hz in rates) '$hz': result[hz]!};
  }

  static String _window(String name, Map<String, int> times, int changes) {
    final total = times.values.fold<int>(0, (sum, ms) => sum + ms);
    if (total == 0) return '$name　暂无采样';
    final share = (100 * (times['120'] ?? 0) / total).toStringAsFixed(1);
    final rates = times.entries.map((e) => '${e.key} Hz ${e.value} ms').join(' · ');
    return '$name　$total ms　120 Hz 占 $share%　变化 $changes 次\n$rates';
  }

  String get scrollReport => [
    _window('推荐滚动累计', scrollDwell, scrollChanges),
    _window('最近一次滚动', lastScrollDwell, lastScrollChanges),
  ].join('\n');
  final bool available;

  static String label(String key) => key == auto ? '自动' : key;
  bool get pending => reason == 'pending';
  String get preference => pending ? '等待初始化'
      : available ? label(selected) : '原模式不可用，暂用自动';

  String get report {
    final scene = switch (reason) {
      'touch' => '触摸',
      'scroll' => '滚动',
      'video' => '视频',
      'saving' => '省电限制',
      'thermal' => '温控限制',
      'manual' => '手动',
      'background' => '后台',
      _ => '空闲',
    };
    final hint = preferred != 0 ? '模式 #$preferred'
        : request > 0 ? '${request.round()} Hz' : '交由系统';
    final state = pending ? preference : '$preference　$scene';
    final rates = dwell.entries.map((e) =>
        '${e.key} Hz ${(e.value / 1000).toStringAsFixed(1)} 秒').join(' · ');
    final history = rates.isEmpty ? '暂无前台采样' : '前台驻留　$rates';
    return '刷新率　Android 原生 · $state\n'
        '系统报告 ${actual.toStringAsFixed(2)} Hz　应用请求 $hint\n'
        '窗口请求更新 $writes 次　相同请求跳过 $duplicates 次\n'
        '系统报告变化 $changes 次　$history';
  }
}

/// Explicit changes are serialized across page lifetimes. Only the latest
/// queued choice may replace the saved key. Reads never perform a write.
final class PixelDisplay extends ChangeNotifier {
  PixelDisplay(this._read, this._save);

  static final shared = PixelDisplay(
    () => GStorage.setting.get(SettingBoxKey.displayMode),
    (key) => GStorage.setting.put(SettingBoxKey.displayMode, key),
  );
  static const _channel = MethodChannel('PiliNara');
  static const _limit = Duration(seconds: 1);
  final Object? Function() _read;
  final Future<void> Function(String) _save;
  Future<void> _tail = Future<void>.value();
  AppLifecycleListener? _lifecycle;
  String? _rollback;
  int _revision = 0;
  bool _painted = false;

  String _saved() {
    final value = _read();
    return value is String ? value : DisplaySnapshot.auto;
  }

  Future<bool> _send(String method, String key) async {
    try {
      return await _channel.invokeMethod<bool>(method, key).timeout(_limit) == true;
    } catch (_) {
      return false;
    }
  }

  // Android display settings also exist on builds without Pixel diagnostics.
  void watchResumes() {
    _lifecycle ??= AppLifecycleListener(onResume: () => unawaited(reattach()));
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  Future<void> restore() {
    _painted = true;
    return _revision == 0 ? _sync('pixelDisplayRestore') : _tail;
  }

  // When an Activity is recreated with a live engine, main() does not
  // necessarily run again. Android ignores this if it already owns a choice.
  Future<void> reattach() => _painted ? _sync('pixelDisplayAttach') : _tail;

  Future<void> _sync(String method) {
    return _tail = _tail.then<void>((_) async {
      try {
        await _send(method, _saved());
      } catch (_) {
        // The settings store may have closed during teardown.
      }
      // Refresh an already-open page once Android has received the saved mode.
      if (hasListeners) notifyListeners();
    });
  }

  Future<DisplaySnapshot?> readSettings() async {
    // A newly opened page must not observe a preceding page's uncommitted mode.
    while (true) {
      final pending = _tail;
      await pending;
      if (pending != _tail) continue;
      final data = await inspect();
      if (pending == _tail) return data;
    }
  }

  Future<DisplaySnapshot?> inspect() async {
    try {
      final data = await _channel.invokeMapMethod<String, dynamic>('pixelDisplay')
          .timeout(_limit);
      return data == null ? null : DisplaySnapshot(data);
    } catch (_) {
      return null;
    }
  }

  Future<bool> select(String key) {
    final ticket = ++_revision;
    final result = _tail.then((_) => _commit(ticket, key));
    _tail = result.then<void>((_) {});
    return result;
  }

  Future<bool> _commit(int ticket, String key) async {
    if (ticket != _revision) return false;
    String previous;
    try {
      previous = _rollback ?? _saved();
      _rollback = null;
    } catch (_) {
      return false;
    }
    try {
      final ok = await _send('pixelDisplaySet', key);
      if (ok && ticket == _revision) {
        if (key != previous) await _save(key);
        return ticket == _revision;
      }
    } catch (_) {
      // Hive reverts a failed put. Restore the matching window preference too.
    }
    if (ticket != _revision) {
      // The next choice can directly replace this uncommitted window mode.
      // Carry its rollback target across any number of superseded choices.
      _rollback = previous;
    } else {
      // A timed-out method can still execute. Restore on the same FIFO channel.
      await _send('pixelDisplayRestore', previous);
    }
    return false;
  }
}
