import 'package:PiliPlus/utils/pixel_volume.dart';

/// The player's persistent target and temporary attenuation are independent.
final class PixelGain {
  bool ducked = false;
  double _target = 1;
  double get target => _target;
  double get output => ducked ? _target * .5 : _target;

  static double bounded(double value, bool boost) =>
      value.isFinite ? value.clamp(0.0, boost ? 2.0 : 1.0).toDouble() : 0.0;

  void select(double value, bool boost) {
    _target = bounded(value, boost);
  }

  /// Mode switches never raise device volume. If increasing the player's gain,
  /// first require a verified reduction on the same adjustable output.
  /// Idle settings must not silently modify another application's device volume.
  static Future<MediaLevel?> prepare({
    required double previous,
    required double gain,
    required bool live,
    required bool Function() valid,
    required Future<MediaLevel?> Function() read,
    required Future<MediaLevel?> Function(MediaLevel, double) write,
  }) async {
    if (!valid() || !previous.isFinite || previous < 0 ||
        !gain.isFinite || gain <= 0 || gain > 3) return null;
    final base = await read();
    final plan = MediaLevel.handoff(base, previous, gain);
    if (!valid() || base == null || plan == null) return null;
    if (previous >= gain) return base;
    if (base.fixed || base.low != 0) return null;
    MediaLevel? actual = base;
    if (!base.silent) {
      if (!live) return null;
      final limit = (plan.target * base.high).floor();
      if (limit >= base.index) return null;
      actual = await write(base, limit / base.high);
      if (!valid() || actual == null || !base.sameDevice(actual) ||
          actual.index > limit || (limit == 0 && !actual.silent)) return null;
    }
    final confirmed = await read();
    if (!valid() || !actual.matches(confirmed)) return null;
    return confirmed;
  }
}
