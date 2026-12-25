/// Distances are relative to the last tick, so small reversals stay quiet.
final class PixelSeekTicks {
  int? _anchor;
  int _lastMs = 0;

  void start(int seconds, int nowMs) {
    _anchor = seconds;
    _lastMs = nowMs;
  }

  bool move(int seconds, int nowMs) {
    final anchor = _anchor;
    if (anchor == null || (seconds - anchor).abs() < 15 ||
        nowMs - _lastMs < 150) {
      return false;
    }
    start(seconds, nowMs);
    return true;
  }

  void stop() => _anchor = null;
}

bool inSystemBackArea(double x, double width, double left, double right) =>
    (left > 0 && x <= left) || (right > 0 && x >= width - right);

/// Collapse sibling callbacks belonging to one gesture without delaying taps.
final class PixelTouchGate {
  String? _previous;
  int? _at;

  bool allow(String kind, int nowMs, {required bool enabled, required bool resumed}) {
    if (!enabled || !resumed) return false;
    final at = _at;
    final interval = _previous == kind ? 75 : 36;
    if (at != null && nowMs - at < interval) return false;
    _previous = kind;
    _at = nowMs;
    return true;
  }
}
