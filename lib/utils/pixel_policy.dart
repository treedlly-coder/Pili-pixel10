import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/models/common/video/video_decode_type.dart';

/// A newer request supersedes an older response even when the newer one fails.
final class FeedSnapshotQueue {
  int _revision = 0;

  void invalidate() => _revision++;

  void Function(void Function()) begin(void Function(void Function()) stage) {
    final ticket = ++_revision;
    return (write) {
      if (ticket != _revision) return;
      stage(() {
        if (ticket == _revision) write();
      });
    };
  }
}

/// Kept with a single batch until its cards survive the display frame.
final class FeedMeasurement {
  int? sent, network, parse;
  int retries = 0;
  bool eligible(bool current, bool displayed) =>
      current && !displayed && sent != null && network != null && parse != null;
}

abstract final class PixelPolicy {
  // A window preference, not an instruction to interpolate the video.
  static int rate(double fps, double speed) {
    final hz = fps * speed;
    if (!hz.isFinite || hz < 1 || hz > 120.2) return 0;
    for (final mode in const [60, 120]) {
      final multiple = (mode / hz).round();
      if (multiple > 0 && (mode - hz * multiple).abs() < 0.25) return mode;
    }
    return 0;
  }

  static List<VideoDecodeFormatType> order(
    List<VideoDecodeFormatType> preferred,
    Set<String> supported,
  ) {
    if (supported.isEmpty) return preferred;
    final all = {...preferred, ...VideoDecodeFormatType.values};
    return [
      ...all.where((e) => supported.contains(e.name)),
      ...all.where((e) => !supported.contains(e.name)),
    ];
  }

  // The optional lower-quality request may run after playback only if it
  // cannot change the initial quality selected for this connection.
  static bool canDeferQuality(int? target, Iterable<int> available, int missing) {
    if (target == null || missing <= 0) return false;
    return available.any((id) => id == target || (id <= target && id > missing));
  }

  static int thumbnailHeight(int pixels) =>
      (((pixels + 15) ~/ 16) * 16).clamp(16, 360).toInt();

  static bool systemBack(int tab, bool directExit) => tab == 0 || directExit;

  static const snapshotLifetime = Duration(hours: 1);
  static const snapshotLimit = 8;
  // Dart String.length counts UTF-16 code units, including JSON punctuation.
  static const maxSnapshotLength = 32768;

  static String? boundedSnapshot(int mid, int at, List<Map<String, dynamic>> items) {
    final out = StringBuffer('{"mid":$mid,"at":$at,"items":[');
    var empty = true;
    for (final item in items.take(snapshotLimit)) {
      // Encode each card once, reserving the comma and closing brackets.
      final encoded = jsonEncode(item);
      if (out.length + (empty ? 0 : 1) + encoded.length + 2 > maxSnapshotLength) continue;
      if (!empty) out.write(',');
      out.write(encoded);
      empty = false;
    }
    if (empty) return null;
    out.write(']}');
    return out.toString();
  }

  // Keep an invalid card from aborting the entire App feed.
  static Iterable<T> decodeCards<T>(List<dynamic> cards,
      T? Function(Map<String, dynamic>) decode) sync* {
    for (final card in cards) {
      if (card is! Map<String, dynamic>) continue;
      T? item;
      try {
        item = decode(card);
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      } on RangeError {
        continue;
      } on NoSuchMethodError {
        continue;
      }
      if (item != null) yield item;
    }
  }

  static bool keepSnapshot({required bool snapshot, required bool manual,
      required bool hasVisible, required int count}) =>
      snapshot && !manual && hasVisible && count == 0;

  static bool validSnapshot(int now, int created, int owner, int current) =>
      current == owner && now >= created && now - created < snapshotLifetime.inMilliseconds;

  // Parse only after checking ownership. One malformed card must not hide
  // the remaining valid recommendations or bypass current user filters.
  static ({List<T> items, String reason}) readFeed<T>(
    Object? raw, int now, int account, T? Function(Map<String, dynamic>) decode,
  ) {
    ({List<T> items, String reason}) miss(String reason) =>
        (items: <T>[], reason: reason);
    if (raw == null) return miss('无快照');
    if (raw is! String || raw.length > maxSnapshotLength) return miss('格式或长度异常');
    try {
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic>) return miss('格式异常');
      final owner = data['mid'], at = data['at'], cards = data['items'];
      if (owner is! int || at is! int || cards is! List) return miss('格式异常');
      if (owner != account) return miss('账号不同');
      if (!validSnapshot(now, at, owner, account)) {
        return miss(now < at ? '时间异常' : '已过期');
      }
      final items = <T>[];
      var bad = 0;
      for (final card in cards.take(snapshotLimit)) {
        if (card is! Map<String, dynamic> || card['card_goto'] != 'av') {
          bad++;
          continue;
        }
        try {
          final item = decode(card);
          if (item != null) items.add(item);
        } catch (_) {
          bad++;
        }
      }
      if (items.isEmpty) return miss(bad == 0 ? '无可用推荐' : '卡片异常');
      return (items: items, reason: '命中 ${items.length} 张 · ${(now - at) ~/ 60000} 分钟前');
    } on FormatException {
      return miss('格式异常');
    }
  }

  static List<T> joinFeed<T>(List<T> shown, Iterable<T> fresh, String? Function(T) id) {
    final seen = shown.map(id).whereType<String>().toSet();
    final merged = List<T>.of(shown);
    for (final item in fresh) {
      final key = id(item);
      if (key == null || seen.add(key)) merged.add(item);
    }
    return merged;
  }
}

/// FrameTiming batches arrive later than the scroll notifications. Keep
/// bounded time intervals so idle frames are not counted as scrolling.
class ScrollSample {
  static const capacity = 2048;
  final _intervals = <({int start, int? end, int hz})>[];
  final _ui = Int32List(capacity);
  final _gpu = Int32List(capacity);
  final _hz = Uint16List(capacity);
  int _cursor = 0;
  int frames = 0;
  int slow = 0;
  int uiSlow = 0;
  int rasterSlow = 0;

  static int _rate(double hz) =>
      hz.isFinite && hz >= 30 && hz <= 240 ? hz.round() : 60;

  void observe(int now, double hz) {
    if (_intervals.isEmpty || _intervals.last.end != null) {
      start(now, hz);
    } else {
      refresh(now, hz);
    }
  }

  void start(int now, double hz) {
    if (_intervals.isNotEmpty && _intervals.last.end == null) return;
    if (_intervals.length == 64) _intervals.removeAt(0);
    _intervals.add((start: now, end: null, hz: _rate(hz)));
  }

  void refresh(int now, double hz) {
    if (_intervals.isEmpty || _intervals.last.end != null ||
        !hz.isFinite || hz < 30 || hz > 240 ||
        _intervals.last.hz == _rate(hz) || now < _intervals.last.start) return;
    stop(now);
    start(now, hz);
  }

  void stop(int now) {
    if (_intervals.isEmpty || _intervals.last.end != null) return;
    final window = _intervals.removeLast();
    _intervals.add((start: window.start, end: now, hz: window.hz));
  }

  void _count(int i, int delta) {
    final budget = (1000000 / _hz[i]).round();
    final ui = _ui[i] > budget;
    final raster = _gpu[i] > budget;
    if (ui) uiSlow += delta;
    if (raster) rasterSlow += delta;
    if (ui || raster) slow += delta;
  }

  void frame(int vsync, int build, int raster) {
    if (build < 0 || raster < 0) return;
    for (var i = _intervals.length - 1; i >= 0; i--) {
      final window = _intervals[i];
      if (vsync < window.start) continue;
      if (window.end != null && vsync > window.end!) return;
      if (frames == capacity) {
        _count(_cursor, -1);
      } else {
        frames++;
      }
      _ui[_cursor] = build;
      _gpu[_cursor] = raster;
      _hz[_cursor] = window.hz;
      _count(_cursor, 1);
      _cursor = (_cursor + 1) % capacity;
      return;
    }
  }

  // Only sort a snapshot when the user opens or copies the report.
  String get report {
    if (frames == 0) return '推荐滚动超预算　—';
    String percentiles(Int32List data) {
      final sorted = data.sublist(0, frames)..sort();
      String at(int p) =>
          (sorted[(frames * p + 99) ~/ 100 - 1] / 1000).toStringAsFixed(2);
      return '${at(95)} / ${at(99)} ms';
    }
    var longest = 0, severe = 0;
    final rates = <int, int>{};
    for (var i = 0; i < frames; i++) {
      final worst = _ui[i] > _gpu[i] ? _ui[i] : _gpu[i];
      if (worst > longest) longest = worst;
      if (worst > 32000) severe++;
      rates[_hz[i]] = (rates[_hz[i]] ?? 0) + 1;
    }
    final buckets = rates.entries.map((e) => '${e.key}Hz ${e.value} 帧').join(' · ');
    final ratio = (100 * slow / frames).toStringAsFixed(1);
    final score = frames < 60 ? '样本不足' : '$ratio%';
    final tail = frames < 60 ? '' :
        '\nUI P95 / P99　${percentiles(_ui)}\n光栅 P95 / P99　${percentiles(_gpu)}';
    return '推荐滚动超预算　$slow/$frames 帧（$score）\n'
        '屏幕报告　$buckets\n'
        'UI 超预算 $uiSlow 帧　光栅超预算 $rasterSlow 帧\n'
        '最长单阶段 ${(longest / 1000).toStringAsFixed(2)} ms　超过 32 ms 共 $severe 帧$tail';
  }
}
