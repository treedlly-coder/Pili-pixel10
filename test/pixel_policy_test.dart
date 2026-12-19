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

  test('do not skip an optional request when it can change quality', () {
    expect(PixelPolicy.canDeferQuality(116, [116, 80], 112), isTrue);
    expect(PixelPolicy.canDeferQuality(80, [116, 80], 112), isTrue);
    expect(PixelPolicy.canDeferQuality(80, [116, 32], 80), isFalse);
    expect(PixelPolicy.canDeferQuality(64, [116, 80], 32), isFalse);
    expect(PixelPolicy.canDeferQuality(112, [116, 80], 64), isTrue);
    expect(PixelPolicy.canDeferQuality(null, [116], 80), isFalse);
  });

  test('grid covers share size buckets with bounded decoding', () {
    expect(PixelPolicy.thumbnailHeight(269), 272);
    expect(PixelPolicy.thumbnailHeight(270), 272);
    expect(PixelPolicy.thumbnailHeight(1800), 360);
    expect(PixelPolicy.thumbnailHeight(0), 16);
  });

  test('frame batches count only the scroll window at the sampled rate', () {
    final sample = ScrollSample()
      ..start(100, 120)
      ..stop(200)
      ..start(300, 60)
      ..stop(400)
      ..frame(90, 30000, 30000)
      ..frame(100, 8200, 8100)
      ..frame(170, 9000, 7000)
      ..frame(250, 20000, 20000)
      ..frame(330, 9000, 12000)
      ..frame(350, 2000, 18000)
      ..frame(420, 50000, 50000);
    expect(sample.frames, 4);
    expect(sample.slow, 2);
  });

  test('invalid refresh rates use 60 Hz and repeated starts are harmless', () {
    final sample = ScrollSample()
      ..stop(0)
      ..start(5, double.nan)
      ..start(6, 120)
      ..frame(10, 10000, 12000)
      ..stop(20)
      ..stop(30)
      ..frame(25, 50000, 50000);
    expect(sample.frames, 1);
    expect(sample.slow, 0);
  });
}
