import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter/services.dart';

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
        duplicates = data['duplicates'] as int;

  static const auto = '#0 0x0 @ 0Hz';
  final List<String> modes;
  final String selected, active, reason;
  final double actual, request;
  final int preferred, writes, duplicates;
  final bool available;

  static String label(String key) => key == auto ? '自动' : key;
  String get preference => available ? label(selected) : '原模式不可用，暂用自动';

  String get report {
    final scene = switch (reason) {
      'touch' => '触摸',
      'scroll' => '滚动',
      'video' => '视频',
      'saving' => '省电限制',
      'thermal' => '温控限制',
      'manual' => '手动',
      'background' => '后台',
      'pending' => '等待初始化',
      _ => '空闲',
    };
    final hint = preferred != 0 ? '模式 #$preferred'
        : request > 0 ? '${request.round()} Hz' : '交由系统';
    return '刷新率　Android 原生 · $preference　$scene\n'
        '系统报告 ${actual.toStringAsFixed(2)} Hz　应用请求 $hint\n'
        '窗口请求更新 $writes 次　相同请求跳过 $duplicates 次';
  }
}

/// Explicit changes are serialized across page lifetimes. Only the latest
/// queued choice may replace the saved key. Reads never perform a write.
final class PixelDisplay {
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

  Future<void> restore() async {
    _painted = true;
    if (_revision != 0) return;
    await _send('pixelDisplayRestore', _saved());
  }

  // When an Activity is recreated with a live engine, main() does not
  // necessarily run again. Android ignores this if it already owns a choice.
  Future<void> reattach() async {
    if (!_painted) return;
    await _tail;
    try {
      await _send('pixelDisplayAttach', _saved());
    } catch (_) {
      // The settings store may have closed during teardown.
    }
  }

  Future<DisplaySnapshot?> readSettings() async {
    // A newly opened page must not observe a preceding page's uncommitted mode.
    await _tail;
    return inspect();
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
      previous = _saved();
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
    // A platform timeout does not cancel the queued Android method.
    // Restore over the same FIFO channel before the next selection.
    await _send('pixelDisplayRestore', previous);
    return false;
  }
}
