import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/utils/pixel_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('request clean frame multiples, including NTSC and speed changes', () {
    for (final fps in [23.976, 24.0]) {
      expect(PixelPolicy.rate(fps, 1), 120);
    }
    for (final fps in [29.97, 30.0, 59.94, 60.0]) {
      expect(PixelPolicy.rate(fps, 1), 60);
    }
    expect(PixelPolicy.rate(60, 2), 120);
    expect(PixelPolicy.rate(24, 2), 0);
    expect(PixelPolicy.rate(24, 1.25), 60);
    for (final fps in [0.0, 25.0, 48.0, 50.0, double.nan, double.infinity]) {
      expect(PixelPolicy.rate(fps, 1), 0);
    }
  });

  test('preserve preference among supported formats and retain fallback', () {
    const pref = [VideoDecodeFormatType.AVC, VideoDecodeFormatType.AV1];
    expect(PixelPolicy.order(pref, {}), pref);
    expect(PixelPolicy.order(pref, {'AV1', 'AVC'}).first, pref.first);
    expect(PixelPolicy.order(pref, {'HEVC'}), [VideoDecodeFormatType.HEVC, ...pref]);
    expect(PixelPolicy.order(pref, {'AV1'}).first, pref.last);
  });

  test('no cross-account, expired or future home snapshots', () {
    expect(PixelPolicy.validSnapshot(899999, 0, 9, 9), isTrue);
    expect(PixelPolicy.validSnapshot(900000, 0, 9, 9), isFalse);
    expect(PixelPolicy.validSnapshot(100, 0, 9, 0), isFalse);
    expect(PixelPolicy.validSnapshot(100, 101, 9, 9), isFalse);
  });

  test('system handles root and direct exit, other tabs return to first', () {
    expect(PixelPolicy.systemBack(0, false), isTrue);
    expect(PixelPolicy.systemBack(2, false), isFalse);
    expect(PixelPolicy.systemBack(2, true), isTrue);
  });
}
