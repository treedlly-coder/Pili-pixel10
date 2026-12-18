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

  factory Format.fromJson(
    Map<String, dynamic> json,
    List<LiveQuality>? liveQn,
  ) => Format(
    formatName: json['format_name'],
    codec: (json['codec'] as List<dynamic>)
        .where(
          (e) =>
              PixelVideo.allowed(e, isLive: true) &&
              (e['url_info'] as List?)?.isNotEmpty == true &&
              PixelVideo.sdr(
                LiveQuality.fromFormat(e['current_qn'], liveQn).desc,
              ),
        )
        .map((e) => CodecItem.fromJson(e as Map<String, dynamic>, liveQn))
        .toList(),
  );
}
