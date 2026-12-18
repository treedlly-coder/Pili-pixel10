import 'package:PiliPlus/utils/pixel10_release.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> release(
  int code, {
  String tag = 'pixel10-v0.1.0',
  String abi = 'arm64-v8a',
  bool draft = false,
  bool prerelease = false,
}) => {
  'tag_name': tag,
  'draft': draft,
  'prerelease': prerelease,
  'assets': [
    {
      'name': 'Pili-pixel10-$code-$abi.apk',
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
      release(8)..['assets'] = [
        null,
        {'name': 'Pili-pixel10-8-arm64-v8a.apk'},
        {
          'name': 'Pili-pixel10-preview-8-arm64-v8a.apk',
          'browser_download_url': 'https://example.org/preview',
        },
        {
          'name': 'Pili-pixel10-8-arm64-v8a.apk.sha256',
          'browser_download_url': 'https://example.org/checksum',
        },
      ],
    ];
    expect(latestPixelRelease(data, includePreRelease: true), isNull);
  });
}
