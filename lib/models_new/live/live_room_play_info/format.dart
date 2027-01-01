import 'package:PiliPlus/utils/pixel_video.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/codec.dart';

class Format {
  String? formatName;
  List<CodecItem> codec;

  Format({
    this.formatName,
    required this.codec,
  });

  // Media3's FLV extractor accepts AVC only. Do not discard HEVC/AV1
  // advertised separately for HLS in the same live room.
  static bool _supported(String? format, Map item) {
    final path = item['base_url']?.toString().split('?').first.toLowerCase();
    if (format?.toLowerCase() != 'flv' && path?.endsWith('.flv') != true) {
      return true;
    }
    final name = item['codec_name']?.toString().toLowerCase();
    return name == 'avc' ||
        name == 'h264' ||
        name == 'h.264' ||
        name?.startsWith('avc1') == true;
  }

  factory Format.fromJson(
    Map<String, dynamic> json,
    List<LiveQuality>? liveQn,
  ) => Format(
    formatName: json['format_name'],
    codec: (json['codec'] as List<dynamic>)
        .where(
          (e) =>
              PixelVideo.allowed(e, isLive: true) &&
              _supported(json['format_name'], e) &&
              (e['url_info'] as List?)?.isNotEmpty == true &&
              PixelVideo.sdr(
                LiveQuality.fromFormat(e['current_qn'], liveQn).desc,
              ),
        )
        .map((e) => CodecItem.fromJson(e as Map<String, dynamic>, liveQn))
        .toList(),
  );
}
