import 'package:PiliPlus/utils/pixel10_release.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> release(
  int code, {
  String tag = 'pixel10-v0.11.1',
  String abi = 'arm64-v8a',
  bool draft = false,
  bool prerelease = false,
}) => {
  'tag_name': tag,
  'draft': draft,
  'prerelease': prerelease,
  'assets': [
    {
      'name': 'PiliPixel-0.11.1-$code-$abi.apk',
      'browser_download_url': 'https://example.org/$code',
    },
  ],
};

void main() {
  test('selects the highest compatible version code independent of order', () {
    final data = [
      release(8, draft: true),
      release(7, tag: 'v2.2.1'),
      release(6, abi: 'x86_64'),
      release(5, prerelease: true),
      release(2),
      release(4),
      release(3),
    ];
    final latest = latestPixelRelease(data, includePreRelease: false);
    expect(latest?.code, 4);
    expect(latest?.asset['browser_download_url'], 'https://example.org/4');
    expect(latestPixelRelease(data, includePreRelease: true)?.code, 5);
  });

  test('skips missing assets, previews and checksum files', () {
    final data = [
      null,
      <String, dynamic>{},
      release(9)..remove('assets'),
      release(2100000001),
      release(10, tag: 'pixel10-v0.11.2'),
      release(11)..['assets'] = [
        for (final name in [
          'Pili-pixel10-11-arm64-v8a.apk',
          'PiliPixel-0.11.1-11-arm64-v8a.unsigned',
          'PiliPixel-0.11.1-11-arm64-v8a-unsigned.apk',
          'PiliPixel-0.11.1-0-arm64-v8a.apk',
        ])
          {'name': name, 'browser_download_url': 'https://example.org/other'},
      ],
      release(8)..['assets'] = [
        null,
        {'name': 'PiliPixel-0.11.1-8-arm64-v8a.apk'},
        {
          'name': 'PiliPixel-0.11.1-preview-8-arm64-v8a.apk',
          'browser_download_url': 'https://example.org/preview',
        },
        {
          'name': 'PiliPixel-0.11.1-8-arm64-v8a.apk.sha256',
          'browser_download_url': 'https://example.org/checksum',
        },
      ],
    ];
    expect(latestPixelRelease(data, includePreRelease: true), isNull);
  });
}
