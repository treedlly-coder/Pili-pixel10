import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    // 静态字段先赋值，避免触发 Pref/Hive 的惰性初始化
    VideoUtils.cdnService = CDNService.ali;
    VideoUtils.customCDNUrl = null;
    VideoUtils.disableAudioCDN = false;
  });

  group('normalizeCustomCDNHost', () {
    test('extracts host from full URL', () {
      expect(
        VideoUtils.normalizeCustomCDNHost('https://example.cdn.test/path?a=1'),
        'example.cdn.test',
      );
    });

    test('accepts bare host with surrounding spaces', () {
      expect(
        VideoUtils.normalizeCustomCDNHost(' example.cdn.test '),
        'example.cdn.test',
      );
    });

    test('rejects host with path/query and blank input', () {
      expect(VideoUtils.normalizeCustomCDNHost('example.cdn.test/'), null);
      expect(VideoUtils.normalizeCustomCDNHost('a.b/c?d=1'), null);
      expect(VideoUtils.normalizeCustomCDNHost(''), null);
      expect(VideoUtils.normalizeCustomCDNHost('   '), null);
      expect(VideoUtils.normalizeCustomCDNHost(null), null);
    });
  });

  group('getCdnUrl custom host', () {
    const mirrorUrl =
        'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/12/34/video.m4s?e=1';
    const bcacheUrl =
        'https://cn-sh-ct-01-01.bilivideo.com/upgcxcode/12/34/video.m4s?e=1';

    test('replaces mirror host with explicit custom host', () {
      expect(
        VideoUtils.getCdnUrl(
          [mirrorUrl],
          defaultCDNService: CDNService.cos,
          customHost: 'custom.cdn.test',
        ),
        'https://custom.cdn.test/upgcxcode/12/34/video.m4s?e=1',
      );
    });

    test('replaces bcache upgcxcode host with custom host', () {
      expect(
        VideoUtils.getCdnUrl(
          [bcacheUrl],
          defaultCDNService: CDNService.ali,
          customHost: 'custom.cdn.test',
        ),
        'https://custom.cdn.test/upgcxcode/12/34/video.m4s?e=1',
      );
    });

    test('global custom host bypasses baseUrl/backupUrl semantics', () {
      VideoUtils.customCDNUrl = 'custom.cdn.test';
      expect(
        VideoUtils.getCdnUrl(
          [mirrorUrl],
          defaultCDNService: CDNService.baseUrl,
        ),
        'https://custom.cdn.test/upgcxcode/12/34/video.m4s?e=1',
      );
      expect(
        VideoUtils.getCdnUrl(
          [mirrorUrl],
          defaultCDNService: CDNService.backupUrl,
        ),
        'https://custom.cdn.test/upgcxcode/12/34/video.m4s?e=1',
      );
    });

    test('applyCustomCDN: false ignores global custom host', () {
      VideoUtils.customCDNUrl = 'custom.cdn.test';
      expect(
        VideoUtils.getCdnUrl(
          [mirrorUrl],
          defaultCDNService: CDNService.cos,
          applyCustomCDN: false,
        ),
        'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/12/34/video.m4s?e=1',
      );
    });

    test('audio with disableAudioCDN ignores custom host', () {
      VideoUtils.customCDNUrl = 'custom.cdn.test';
      VideoUtils.disableAudioCDN = true;
      expect(
        VideoUtils.getCdnUrl(
          [mirrorUrl],
          defaultCDNService: CDNService.ali,
          isAudio: true,
        ),
        mirrorUrl,
      );
    });

    test('api-like urls are skipped', () {
      expect(
        VideoUtils.getCdnUrl(
          [
            'https://api.bilibili.com/x/player/playurl?cid=1',
            mirrorUrl,
          ],
          customHost: 'custom.cdn.test',
        ),
        'https://custom.cdn.test/upgcxcode/12/34/video.m4s?e=1',
      );
    });

    test('blocked-prefix host falls back to builtin replacement', () {
      expect(
        VideoUtils.getCdnUrl(
          ['https://bvc1.akamaized.net/upgcxcode/12/34/video.m4s'],
          defaultCDNService: CDNService.ali,
          customHost: 'custom.cdn.test',
        ),
        'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/12/34/video.m4s',
      );
    });

    test('forged suffix host is not replaced with custom host', () {
      expect(
        VideoUtils.getCdnUrl(
          ['https://bilivideo.evil.com/upgcxcode/12/34/video.m4s'],
          defaultCDNService: CDNService.ali,
          customHost: 'custom.cdn.test',
        ),
        'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/12/34/video.m4s',
      );
    });

    test('without custom host keeps builtin behavior', () {
      expect(
        VideoUtils.getCdnUrl([mirrorUrl], defaultCDNService: CDNService.cos),
        'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/12/34/video.m4s?e=1',
      );
      expect(
        VideoUtils.getCdnUrl(
          [mirrorUrl],
          defaultCDNService: CDNService.backupUrl,
        ),
        mirrorUrl,
      );
      expect(
        VideoUtils.getCdnUrl(
          [mirrorUrl],
          defaultCDNService: CDNService.baseUrl,
        ),
        mirrorUrl,
      );
    });
  });

  group('signed mirrors and MCDN routing', () {
    const path = '/upgcxcode/12/34/a.m4s';
    const query = '?os=mcdn&trid=s&uparams=os%2Ctrid&upsig=a%2fb%2B+x';
    const mirror = 'https://upos-sz-mirrorcoso1.bilivideo.com$path$query';
    const edge = 'https://n1.edge.mountaintoys.cn:4483$path$query';
    const relay = 'https://n2.edge.mountaintoys.cn:8082/v1/resource$path$query';
    const missing = 'https://n3.edge.mountaintoys.cn:4483$path?os=mcdn&uparams=os%2Ctrid';
    const ali = 'https://upos-sz-mirrorali.bilivideo.com';
    const overrideHost = 'custom.cdn.test';

    test('automatic selection preserves the entire signed mirror in all six orders', () {
      VideoUtils.cdnService = CDNService.backupUrl;
      for (final urls in const [
        [mirror, edge, relay], [mirror, relay, edge],
        [edge, mirror, relay], [edge, relay, mirror],
        [relay, edge, mirror], [relay, mirror, edge],
      ]) {
        expect(VideoUtils.getCdnUrl(urls), mirror);
        expect(VideoUtils.getCdnUrl(urls, isAudio: true), mirror);
      }
    });

    test('configured target takes the mirror path ahead of every edge', () {
      const other = 'https://n.edge.mountaintoys.cn:4483/upgcxcode/b.m4s$query';
      for (final urls in const [[other, mirror], [mirror, other]]) {
        expect(VideoUtils.getCdnUrl(urls), '$ali$path$query');
      }
    });

    test('os=mcdn needs named uparams for a rewrite but not direct playback', () {
      const direct = 'https://upos-sz-mirrorcos.bilivideo.com$path?os=mcdn';
      const rawEdge = 'https://n.edge.mountaintoys.cn:8082$path?os=mcdn';
      for (final suffix in const ['', '&uparams=', '&uparams=%2C%20']) {
        final original = direct + suffix;
        expect(VideoUtils.getCdnUrl([original]), original);
        expect(VideoUtils.getCdnUrl([original], customHost: overrideHost), original);
        expect(VideoUtils.getCdnUrl([rawEdge + suffix]), isEmpty);
        expect(VideoUtils.getCdnUrl([original, mirror]), '$ali$path$query');
      }
    });

    test('configured targets drop the edge port and retain signed query bytes', () {
      for (final candidate in [
        edge,
        'http://n1.mcdn.bilivideo.cn:4483$path$query',
        'https://n1.mcdn.bilivideo.cn:8082$path$query',
      ]) {
        expect(VideoUtils.getCdnUrl([candidate]), '$ali$path$query');
        expect(VideoUtils.getCdnUrl([candidate], customHost: overrideHost),
            'https://$overrideHost$path$query');
      }
    });

    test('incomplete, embedded, expired or edge-only paths cannot win a rewrite', () {
      for (final bad in const [
        relay, missing,
        'https://n.edge.mountaintoys.cn:4483$path?trid=&uparams=trid',
        'https://n.edge.mountaintoys.cn:4483$path?deadline=1',
        'https://n.edge.mountaintoys.cn/other?next=$path',
        'https://upos-sz-mirrorcos.bilivideo.com$path?uparams=trid',
      ]) {
        for (final urls in [[bad, edge], [edge, bad]]) {
          expect(VideoUtils.getCdnUrl(urls), '$ali$path$query');
        }
        expect(VideoUtils.getCdnUrl([bad]), isNot(startsWith(ali)));
      }
    });

    test('forged host suffix cannot transfer a token to a configured host', () {
      const forged = 'https://edge.mountaintoys.cn.invalid$path$query';
      expect(VideoUtils.getCdnUrl([forged], customHost: overrideHost), isEmpty);
    });

    test('fixed audio never inherits a custom or builtin mirror substitution', () {
      VideoUtils.disableAudioCDN = true;
      VideoUtils.customCDNUrl = overrideHost;
      const nonStandard = 'https://upos-sz-mirrorcos.bilivideo.com:8082$path$query';
      expect(VideoUtils.getCdnUrl([edge], isAudio: true), isEmpty);
      expect(VideoUtils.getCdnUrl([nonStandard, mirror], isAudio: true), mirror);
      expect(VideoUtils.getCdnUrl([nonStandard], isAudio: true), isEmpty);
      expect(VideoUtils.getCdnUrl([edge, mirror], isAudio: true), mirror);
    });
  });
}
