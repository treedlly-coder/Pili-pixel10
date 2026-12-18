import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/playurl.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Build quality and codec menus from supported tracks', () {
    final url = PlayUrlModel.fromJson({
      'accept_quality': [126, 125, 116, 80],
      'support_formats': [
        {
          'quality': 126,
          'codecs': ['dvh1'],
        },
        {
          'quality': 116,
          'codecs': ['avc1', 'dvh1'],
        },
      ],
      'dash': {
        'video': [
          {'id': 126, 'codecs': 'dvh1'},
          {'id': 125, 'codecs': 'hev1'},
          {'id': 116, 'codecs': 'avc1', 'frameRate': '60000/1001'},
          {'id': 116, 'codecs': 'dvh1'},
          {'id': 80, 'codecs': 'hev1', 'height': 2160, 'width': 3840},
          {'id': 64, 'codecs': 'hev1', 'frame_rate': 30},
        ],
        'audio': [
          {'id': 30255},
          {'id': 30280},
        ],
        'dolby': {
          'audio': [
            {'id': 30250},
          ],
        },
      },
    });
    expect(url.acceptQuality, [116, 64]);
    expect(url.supportFormats!.map((e) => e.quality), [116, 64]);
    expect(url.supportFormats!.first.codecs, ['avc1']);
    expect(url.dash!.audio!.single.id, 30280);
  });

  test('No unsupported fallback on DASH or a single file', () {
    final url = PlayUrlModel.fromJson({
      'quality': 120,
      'durl': [
        {'url': 'https://example.invalid/movie'},
      ],
      'dash': {
        'video': [
          {'id': 80, 'codecs': 'avc1', 'fps': 120},
        ],
      },
    });
    expect(url.durl, isNull);
    expect(url.dash!.video, isEmpty);
    expect(url.missingVideoQualityBelowHighest, -1);
  });

  test('Filter live tiers and remove empty streams', () {
    Map<String, dynamic> stream(int qn) => {
      'format': [
        {
          'codec': [
            {
              'codec_name': 'avc',
              'current_qn': qn,
              'accept_qn': [30000, 10000, 400, 250, 150],
              'base_url': '/stream',
              'url_info': [
                {'host': 'https://example.invalid', 'extra': ''},
              ],
            },
          ],
        },
      ],
    };
    final live = Playurl.fromJson({
      'g_qn_desc': [
        {'qn': 250, 'desc': 'HDR'},
      ],
      'stream': [stream(30000), stream(250), stream(400)],
    });
    final codec = live.stream.single.format.single.codec.single;
    expect(codec.currentQn.code, 400);
    expect(codec.acceptQn.map((e) => e.code), [400, 150]);
  });
}
