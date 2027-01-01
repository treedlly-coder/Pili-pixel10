import 'package:PiliPlus/models_new/live/live_room_play_info/playurl.dart';
import 'package:PiliPlus/utils/pixel_video.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const video = {
    'id': 116,
    'codecs': 'av01.0.08M.08',
    'width': 1920,
    'height': 1080,
  };
  test('SDR landscape and portrait, including NTSC rates', () {
    for (final rate in ['60000/1001', '60/1', 30, 60]) {
      expect(PixelVideo.allowed({...video, 'frameRate': rate}), isTrue);
    }
    expect(
      PixelVideo.allowed({...video, 'width': 1080, 'height': 1920}),
      isTrue,
    );
  });
  test('nominal 60 fps tolerates minor container rounding only', () {
    for (final rate in [60.001, '60300/1000', '121/2']) {
      expect(PixelVideo.allowed({...video, 'frameRate': rate}), isTrue);
    }
    for (final rate in ['60501/1000', 61, 'NaN', 'Infinity', '1/0', '1/2/3']) {
      expect(PixelVideo.fits(fps: rate), isFalse);
    }
    expect(PixelVideo.fits(width: 2560, height: 1080, fps: 60.1), isFalse);
    expect(PixelVideo.allowed({...video, 'frameRate': 60.1, 'id': 120}), isFalse);
  });
  test('Reject high resolutions, unknown tiers and high frame rates', () {
    for (final id in [100, 120, 125, 126, 127, 129, 999]) {
      expect(PixelVideo.allowed({...video, 'id': id}), isFalse);
    }
    for (final rate in ['61000/1000', '60/0', 90, 120]) {
      expect(PixelVideo.allowed({...video, 'frame_rate': rate}), isFalse);
    }
    expect(PixelVideo.allowed({...video, 'height': 1440}), isFalse);
    expect(PixelVideo.allowed({...video, 'width': 3840}), isFalse);
  });
  test('SDR tier cannot override incompatible metadata', () {
    for (final codec in ['dvh1.01', 'dvhe.04', 'dvav', 'dva1']) {
      expect(PixelVideo.allowed({...video, 'codecs': codec}), isFalse);
    }
    for (final transfer in ['pq', 'smpte2084', 'hlg', 16, 18]) {
      expect(
        PixelVideo.allowed({...video, 'color_transfer': transfer}),
        isFalse,
      );
    }
    expect(PixelVideo.allowed({'quality': 80}, file: true), isTrue);
    expect(PixelVideo.allowed({'quality': 125}, file: true), isFalse);
  });
  test('Live excludes unbounded original quality and Dolby streams', () {
    expect(
      PixelVideo.allowed({
        'current_qn': 400,
        'codec_name': 'avc',
      }, isLive: true),
      isTrue,
    );
    for (final qn in [10000, 15000, 20000, 25000, 30000]) {
      expect(PixelVideo.allowed({'current_qn': qn}, isLive: true), isFalse);
    }
    expect(
      PixelVideo.allowed({'current_qn': 250, 'is_hdr': true}, isLive: true),
      isFalse,
    );
  });
  test('Live keeps AVC FLV and compatible HLS tracks in their own streams', () {
    Map<String, dynamic> track(String name, String path) => {
      'codec_name': name,
      'current_qn': 400,
      'accept_qn': [400],
      'base_url': path,
      'url_info': [
        {'host': 'https://example.invalid', 'extra': ''},
      ],
    };

    final live = Playurl.fromJson({
      'stream': [
        {
          'protocol_name': 'http_stream',
          'format': [
            {
              'format_name': 'flv',
              'codec': [
                track('hevc', '/unsupported'),
                track('avc', '/ok.flv'),
                track('H.264', '/ok2.flv'),
                {...track('h264', '/hdr.flv'), 'is_hdr': true},
              ],
            },
            {
              'codec': [track('av1', '/unsupported.FLV?token=example')],
            },
          ],
        },
        {
          'protocol_name': 'http_hls',
          'format': [
            {
              'format_name': 'fmp4',
              'codec': [
                track('hevc', '/ok.m3u8'),
                track('av1', '/ok2.m3u8'),
                {...track('avc', '/fast.m3u8'), 'fps': 120},
              ],
            },
          ],
        },
      ],
    });
    expect(live.stream, hasLength(2));
    expect(
      live.stream.first.format.single.codec.map((e) => e.codecName),
      ['avc', 'H.264'],
    );
    expect(
      live.stream.last.format.single.codec.map((e) => e.codecName),
      ['hevc', 'av1'],
    );
  });
}
