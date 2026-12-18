part of 'base_quality.dart';

class LiveQuality extends BaseQuality {
  const LiveQuality(super.code, super.desc);

  static const LiveQuality bluRay = .new(400, '蓝光');
  static const LiveQuality superHD = .new(250, '超清');
  static const LiveQuality smooth = .new(150, '高清');
  static const LiveQuality flunt = .new(80, '流畅');

  static const List<LiveQuality> values = [
    bluRay,
    superHD,
    smooth,
    flunt,
  ];

  static final _codeMap = {for (final i in values) i.code: i};

  LiveQuality.fromId(super.code) : super.fromId();

  factory LiveQuality.fromCode(int code) => _codeMap[code] ?? .fromId(code);

  LiveQuality.fromJson(Map<String, dynamic> json)
    : super(json['qn'] ?? -1, json['desc'] ?? json['qn'].toString());

  factory LiveQuality.fromFormat(int code, List<LiveQuality>? liveQn) {
    if (liveQn != null && liveQn.isNotEmpty) {
      for (final qn in liveQn) {
        if (qn.code == code) {
          return qn;
        }
      }
    }

    return .fromCode(code);
  }
}
