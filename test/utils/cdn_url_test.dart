import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const cosov =
      'https://upos-sz-mirrorcosov.bilivideo.com/upgcxcode/01/video.m4s'
      '?os=cosovbv&upsig=cosov-signature';
  const akamai =
      'https://upos-hz-mirrorakam.akamaized.net/upgcxcode/01/video.m4s'
      '?os=akam&upsig=akamai-signature&hdnts=exp%3D123~hmac%3Dabc&x=one%2btwo';
  const mcdn = 'https://example.mcdn.bilivideo.cn:4483/v1/resource/video.m4s';

  setUp(() {
    VideoUtils.cdnService = CDNService.akamai;
    VideoUtils.customCDNUrl = null;
    VideoUtils.disableAudioCDN = false;
  });

  test('Akamai selects its signed backup without changing any bytes', () {
    expect(VideoUtils.getCdnUrl([cosov, akamai]), akamai);
  });

  test('Akamai keeps a signed primary URL', () {
    expect(VideoUtils.getCdnUrl([akamai, cosov]), akamai);
  });

  test('Akamai finds its backup after a relay URL', () {
    expect(VideoUtils.getCdnUrl([mcdn, cosov, akamai]), akamai);
  });

  test('missing Akamai uses a direct candidate before a protected relay', () {
    expect(VideoUtils.getCdnUrl([cosov]), cosov);
    expect(VideoUtils.getCdnUrl([mcdn, cosov]), cosov);
    final proxy = Uri.parse(VideoUtils.getCdnUrl([mcdn]));
    expect(proxy.origin, 'https://proxy-tf-all-ws.bilivideo.com');
    expect(proxy.queryParameters['url'], mcdn);
  });

  test('Akamai selects the signed audio backup too', () {
    expect(VideoUtils.getCdnUrl([cosov, akamai], isAudio: true), akamai);
  });

  test('disabled audio CDN still keeps the original audio mirror', () {
    VideoUtils.disableAudioCDN = true;
    expect(VideoUtils.getCdnUrl([cosov, akamai], isAudio: true), cosov);
    expect(VideoUtils.getCdnUrl([akamai, cosov], isAudio: true), cosov);
    expect(VideoUtils.getCdnUrl([mcdn, akamai], isAudio: true), akamai);
    expect(VideoUtils.getCdnUrl([cosov, akamai]), akamai);
  });

  test('base and backup selection retain their existing behavior', () {
    expect(
      VideoUtils.getCdnUrl([
        mcdn,
        cosov,
        akamai,
      ], defaultCDNService: CDNService.baseUrl),
      mcdn,
    );
    expect(
      VideoUtils.getCdnUrl([
        mcdn,
        cosov,
        akamai,
      ], defaultCDNService: CDNService.backupUrl),
      cosov,
    );
  });

  test('other configured mirrors retain their existing behavior', () {
    expect(
      VideoUtils.getCdnUrl([cosov, akamai], defaultCDNService: CDNService.ali),
      Uri.parse(cosov).replace(host: CDNService.ali.host).toString(),
    );
  });

  test('Akamai hostname must match exactly', () {
    const lookalike =
        'https://upos-hz-mirrorakam.akamaized.net.example.com/video.m4s';
    expect(VideoUtils.getCdnUrl([cosov, lookalike, akamai]), akamai);
    expect(VideoUtils.getCdnUrl([cosov, lookalike]), cosov);
    expect(VideoUtils.getCdnUrl([lookalike, cosov]), cosov);
    expect(VideoUtils.getCdnUrl([lookalike]), isEmpty);
  });

  test('an expired Akamai source cannot be selected as its own fallback', () {
    const expired = '$akamai&expires=1';
    expect(VideoUtils.getCdnUrl([expired, cosov]), cosov);
    expect(VideoUtils.getCdnUrl([expired]), isEmpty);
  });

  test('custom mirror takes priority over the saved Akamai preference', () {
    const replacement = 'https://custom.cdn.test/upgcxcode/01/video.m4s'
        '?os=cosovbv&upsig=cosov-signature';
    VideoUtils.customCDNUrl = 'custom.cdn.test';
    expect(VideoUtils.getCdnUrl([akamai, cosov]), replacement);
    expect(VideoUtils.getCdnUrl([akamai, cosov], applyCustomCDN: false), akamai);
    expect(VideoUtils.getCdnUrl([akamai]), akamai);
    VideoUtils.customCDNUrl = null;
    expect(VideoUtils.getCdnUrl([cosov, akamai], customHost: 'custom.cdn.test'), replacement);
  });

  test('explicit Akamai target does not borrow a non-Akamai signature', () {
    VideoUtils.cdnService = CDNService.ali;
    VideoUtils.customCDNUrl = CDNService.akamai.host;
    expect(VideoUtils.getCdnUrl([cosov, akamai]), akamai);
    expect(VideoUtils.getCdnUrl([cosov]), cosov);
  });
}
