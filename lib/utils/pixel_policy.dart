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

  static bool systemBack(int tab, bool directExit) => tab == 0 || directExit;

  static bool validSnapshot(int now, int created, int owner, int current) =>
      current == owner && now >= created && now - created < 15 * 60 * 1000;
}
