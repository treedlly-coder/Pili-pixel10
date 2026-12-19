import 'package:PiliPlus/models/common/video/video_decode_type.dart';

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

  static bool validSnapshot(int now, int created, int owner, int current) =>
      current == owner && now >= created && now - created < 15 * 60 * 1000;
}

/// FrameTiming batches arrive later than the scroll notifications. Keep
/// bounded time intervals so idle frames are not counted as scrolling.
class ScrollSample {
  final _intervals = <({int start, int? end, int budget})>[];
  int frames = 0;
  int slow = 0;

  void start(int now, double hz) {
    if (_intervals.isNotEmpty && _intervals.last.end == null) return;
    if (_intervals.length == 24) _intervals.removeAt(0);
    final rate = hz.isFinite && hz >= 30 && hz <= 240 ? hz : 60.0;
    _intervals.add((start: now, end: null, budget: (1000000 / rate).round()));
  }

  void stop(int now) {
    if (_intervals.isEmpty || _intervals.last.end != null) return;
    final window = _intervals.removeLast();
    _intervals.add((start: window.start, end: now, budget: window.budget));
  }

  void frame(int vsync, int build, int raster) {
    for (final window in _intervals.reversed) {
      if (vsync < window.start) continue;
      if (window.end != null && vsync > window.end!) return;
      frames++;
      if (build > window.budget || raster > window.budget) slow++;
      return;
    }
  }
}
