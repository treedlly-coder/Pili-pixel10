import 'dart:async';

import 'package:PiliPlus/utils/pixel_playback.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const va = 'https://a.bilivideo.com/v?deadline=900';
  const vb = 'https://b.bilivideo.com/v?deadline=900';
  const vc = 'https://c.bilivideo.com/v?deadline=900';
  const aa = 'https://a.bilivideo.com/a?deadline=900';
  const ab = 'https://b.bilivideo.com/a?deadline=900';
  const ac = 'https://c.bilivideo.com/a?deadline=900';

  test('real opens A and B prefer fresh C even over new A and B signatures', () {
    final h = StartupTrackHistory()..opened(va, aa)..opened(vb, ab);
    final videos = [va, vb, '$va&new=1', '$vb&new=2', vc];
    final audios = [aa, ab, '$aa&new=1', '$ab&new=2', ac];
    for (var i = 0; i < 2; i++) {
      expect(h.choose(videos, audios, currentVideo: vb, currentAudio: ab), (vc, ac));
    }
    h.opened(vc, ac);
    expect(h.choose([va, vb, vc], [aa, ab, ac], currentVideo: vc,
        currentAudio: ac), isNot(anyOf((va, aa), (vb, ab), (vc, ac))));
  });

  test('split retries keep the unaffected track and avoid prior bad URLs', () {
    final h = StartupTrackHistory()..opened(va, aa, failedTrack: '音频');
    expect(h.choose([vb, va], [aa, ab], currentVideo: va,
        currentAudio: aa, failedTrack: '音频'), (va, ab));
    h.opened(va, ab, failedTrack: '视频');
    expect(h.choose([va, vc], [aa, ac, ab], currentVideo: va,
        currentAudio: ab, failedTrack: '视频'), (vc, ab));
    expect(h.choose([va, vb], [aa], currentVideo: va, currentAudio: ab), isNull);
    h.opened(vc, ac, failedTrack: '双轨');
    expect(h.choose([vc], [ac, ab], currentVideo: vc, currentAudio: ac), isNull);
    expect(h.choose([vb], [ac], currentVideo: vc, currentAudio: ac), isNull);
    expect([aa, ac].any(h.audioAvailable), isFalse);
    expect([aa, ac, ab].any(h.audioAvailable), isTrue);
  });

  test('V03 never falls back to special, expired or off-domain URLs', () {
    final urls = StartupTrackHistory.eligible([
      'https://a.mcdn.bilivideo.com/v',
      'https://a.bilivideo.com/v?os=mcdn',
      'https://a.bilivideo.com/v?deadline=120',
      'https://untrusted.invalid/v', 'http://a.bilivideo.com/v', va,
    ], 100);
    expect(urls.toList(), [va]);
  });

  test('single-route retries distinguish renewed URLs, exhaustion and a new playback', () {
    final h = StartupTrackHistory()..opened(va, null);
    expect(h.choose([va], [], currentVideo: va, currentAudio: null), isNull);
    expect(h.choose([va, '$va&fresh=1'], [], currentVideo: va,
        currentAudio: null), ('$va&fresh=1', null));
    expect(h.canReconnect(va, null, manual: false), isTrue);
    expect(h.canReconnect(va, null, manual: true), isTrue);
    h.manualReconnected();
    expect(h.canReconnect(va, null, manual: true), isFalse);
    h.opened(vb, null);
    expect(h.choose([va, vb], [], currentVideo: vb, currentAudio: null), isNull);
    expect(h.canReconnect(vb, null, manual: true), isFalse);
    final next = StartupTrackHistory()..opened(va, null, failedTrack: '视频');
    expect(next.canReconnect(va, null, manual: true), isFalse);
    expect(next.choose([va, vb], [], currentVideo: va, currentAudio: null)?.$1, vb);
  });

  test('both probes converge on the same protected startup deadlines', () {
    final w = StartupWindow(0);
    expect(StartupWindow.followingProbeMs, 900);
    expect(StartupWindow.probeMs, 1500);
    for (final ms in [900, 915, 1400, 1500, 1900, 1999]) {
      expect(StartupWindow.nextCheckAfter(ms), 2000);
      expect(w.due(ms, backup: true), isFalse);
      expect(w.due(ms, backup: false), isFalse);
    }
    expect(StartupWindow.nextCheckAfter(2000), 2500);
    expect(StartupWindow.nextCheckAfter(3059), 3500);
    expect(StartupWindow.nextCheckAfter(7501), 8000);
    expect(StartupWindow.nextCheckAfter(11999), 12000);
    w.sample(400, 900);
    expect(w.due(4500, backup: true), isFalse);
    expect(w.due(4900, backup: false), isFalse);
    expect(w.due(8000, backup: true), isTrue);
    w.sample(1200, 7600);
    expect(w.due(8000, backup: true), isFalse);
  });

  test('late landing after a partial sample is not continuous playback', () {
    final m = StartupMotion(const Duration(seconds: 2));
    expect(m.note(const Duration(milliseconds: 100)), isFalse);
    expect(m.note(const Duration(seconds: 2)), isFalse);
    expect(m.note(const Duration(seconds: 2)), isFalse);
    expect(m.note(const Duration(milliseconds: 2250)), isTrue);
  });

  test('direct failures include loopback HTTP, not strings inside URL values', () {
    expect(StartupWindow.mediaOpenError('Failed to open http://127.0.0.1:8888/denied'), isTrue);
    expect(StartupWindow.mediaOpenError('Cannot open edl://demo'), isTrue);
    expect(StartupWindow.mediaOpenError('https://cdn.test/?failed to open http://'), isFalse);
  });

  test('following shares outstanding CID only and honours the last tap', () async {
    final nav = FeedLookup<int>();
    final request = Completer<int>();
    var count = 0;
    Future<int> load() { count++; return request.future; }
    final first = nav.choices.reserve();
    final a = nav.resolve((1, 'BV'), load);
    final b = nav.resolve((1, 'BV'), load);
    final last = nav.choices.reserve();
    expect(identical(a, b), isTrue);
    expect(count, 1);
    request.complete(7);
    expect(await b, 7);
    expect(nav.choices.accepts(first), isFalse);
    expect(nav.choices.accepts(last), isTrue);
    expect(await nav.resolve((1, 'BV'), () async => 8), 8);
    await expectLater(nav.resolve(9, () => throw StateError('failed')), throwsStateError);
    expect(await nav.resolve(9, () async => 12), 12);
  });

  test('regular backup and renewal never promote direct special tracks', () {
    const main = 'https://a.bilivideo.com/video';
    const special = 'https://cdn.mcdn.bilivideo.com/v1/resource';
    const tagged = 'https://b.bilivideo.com/x?os=mcdn';
    expect(alternateTrack(main, [special, tagged], 1), main);
    expect(refreshedTrack(main, [special, tagged], 1), isNull);
    expect(initialTrack('$main?deadline=100', ['$main?deadline=100'], 100), isEmpty);
  });

  test('default route keeps original signed hosts, tokens and expiry policy', () {
    const ali = 'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/x?sig=x%2Fy';
    const api = 'https://upos-sz-302.bilivideo.com/upgcxcode/x?sig=x%2Fy';
    const bad = 'https://b.bilivideo.com/a?deadline=1030';
    const foreign = 'https://u@c.bilivideo.com/a';
    expect(initialTrack(ali, [api], 1000), api);
    expect(initialTrack(ali, [api, ali], 1000), ali);
    expect(initialTrack(bad, [bad, foreign, api], 1000), api);
    expect(initialTrack(ali, [foreign, 'https://a.mcdn.bilivideo.com/v1/resource',
      'https://a.bilivideo.com/upgcxcode/x?os=mcdn'], 1000), ali);
    expect(trackSummary(api, [api, api, bad, foreign], 1000), '相同2/时效1/受限1');
  });

  test('only explicit failures and unique track matches are attributed', () {
    const video = 'https://a.bilivideo.com/v?sig=hidden';
    const audio = 'https://b.bilivideo.com/a?sig=private';
    final report = OpenReport(PlayEntry.manual, 2000, true, false);
    expect(playerErrorKind('TLS handshake complete'), isNot('TLS'));
    expect(playerErrorKind('SSL read interrupted'), isNot('TLS'));
    report.error('TLS handshake failed edl://$video;$audio', video: video, audio: audio);
    expect(report.trackHint, isNull);
    report.error('HTTP 403 $audio', video: video, audio: audio);
    expect(report.trackHint, '音频');
    report..reopens = 1..changing = true..error('TLS error $video');
    expect(report.retryError, isNull);
    expect(report.handoffError, 'TLS');
    expect(report.summary, isNot(contains('bilivideo')));
    expect(report.summary, isNot(contains('private')));
  });

  test('a renewal only returns complete current signed addresses', () {
    const old = 'https://a.bilivideo.com/v?deadline=2222';
    const renewed = 'https://a.bilivideo.com/v?deadline=3333&sig=x%2Fy';
    const alt = 'https://b.bilivideo.cn/v?deadline=4444&sig=a%2Bb';
    expect(refreshedTrack(old, [old, renewed, alt], 1000), alt);
    expect(refreshedTrack(old, [old, renewed], 1000), renewed);
    expect(refreshedTrack(old, [old], 1000), old);
    expect(refreshedTrack(old, [
      'http://a.bilivideo.com/v', 'https://b.bilivideo.com/v?deadline=1029',
      'https://a.bilivideo.com.evil.test/v', 'https://u@a.bilivideo.com/v',
      'https://a.bilivideo.com/v#frag',
    ], 1000), isNull);
  });

  test('silent start switches early only with a spare route', () {
    final w = StartupWindow(2000)..sample(2000, 800);
    expect(w.due(1999, backup: true), isFalse);
    expect(w.due(2000, backup: true), isTrue);
    expect(w.due(3499, backup: false), isFalse);
    expect(w.due(3500, backup: false), isTrue);
    expect(w.due(7999, backup: false, retried: true), isFalse);
    expect(w.due(8000, backup: false, retried: true), isTrue);
  });

  test('recent real progress protects both early deadlines', () {
    final w = StartupWindow(0)..sample(260, 600);
    expect(w.due(2000, backup: true), isFalse);
    expect(w.due(3500, backup: false), isFalse);
    expect(w.due(7999, backup: true), isFalse);
    expect(w.due(8000, backup: true), isTrue);
  });

  test('startup errors do not speed up live or mid-play reconnects', () {
    for (final spare in [true, false]) {
      for (final network in [true, false]) {
        expect(StartupWindow.errorDelay(startup: false, network: network, backup: spare), 3000);
        expect(StartupWindow.errorDelay(startup: true, network: network, backup: spare),
            network && spare ? 500 : 1200);
      }
    }
  });

  test('feed attribution uses button time for manual starts only', () {
    final history = PlayHistory();
    PixelPlayback sample(PlayFeed feed, int ms, {bool retry = false}) =>
        PixelPlayback(150, reused: false)
          ..attempt = (PlayAttempt(100, false)..feed = feed)
          ..entry = PlayEntry.manual
          ..tapAt = 100
          ..retries = retry ? 1 : 0
          ..frame(ms + 100);
    final slow = sample(PlayFeed.following, 5102, retry: true);
    history..add(slow)..add(slow)..add(sample(PlayFeed.home, 750))
        ..add(sample(PlayFeed.home, 800))
        ..add(sample(PlayFeed.home, 9999)..entry = PlayEntry.automatic);
    expect(history.report, contains('首页 775 ms（2 次，重试 0 次）'));
    expect(history.report, contains('关注 5102 ms（1 次，重试 1 次）'));
  });

  test('buffer growth earns bounded time, repeats do not', () {
    final w = StartupWindow(2000)..sample(2500, 4900);
    expect(w.due(5000, backup: true), isFalse);
    w.sample(2500, 7900);
    expect(w.due(8000, backup: true), isTrue);
    w.sample(3000, 8100);
    expect(w.due(9000, backup: true), isFalse);
    w.sample(3500, 11900);
    expect(w.due(12000, backup: true), isTrue);
  });

  test('network signals exclude codec issues and text inside URLs', () {
    for (final msg in ['HTTP error 403 Forbidden', 'Connection reset by peer',
        'TLS handshake failed', 'SSL_ERROR: TLS error', 'SSL_connect failed',
        'certificate verification failed', 'Failed to resolve hostname', 'Network is unreachable']) {
      expect(StartupWindow.networkError(msg), isTrue);
    }
    for (final msg in ['MediaCodec timeout', 'Failed to open https://cdn/a?network=1',
        'HTTP 4031', 'audio output error', 'TLS 1.3 negotiated',
        'https://cdn.test/tls?ssl_connect failed', 'TLS handshake complete']) {
      expect(StartupWindow.networkError(msg), isFalse);
    }
  });

  test('only host pairs survive, and promotion expires', () {
    final r = StartupRoutes();
    final main = StartupRoutes.key('https://a.test/v?key=private', 'https://c.test/a');
    final alt = StartupRoutes.key('https://b.test/v', 'https://c.test/a');
    expect(main, 'a.test|c.test');
    r.note(main, 0, false);
    expect(r.preferBackup(main, alt, 1), isFalse);
    r.note(alt, 2, true);
    expect(r.preferBackup(main, alt, 3), isTrue);
    expect(r.preferBackup(main, main, 3), isFalse);
    expect(r.preferBackup(main, alt, 300000), isFalse);
  });

  test('latency only promotes consistently better equally reliable routes', () {
    final r = StartupRoutes()..note('a', 0, true, motionMs: 1600)
        ..note('b', 1, true, motionMs: 800);
    expect(r.preferBackup('a', 'b', 2), isFalse);
    r..note('a', 3, true, motionMs: 1800)..note('b', 4, true, motionMs: 900);
    expect(r.preferBackup('a', 'b', 5), isTrue);
    expect(r.preferBackup('b', 'a', 5), isFalse);
    r..note('b', 6, false)..note('b', 7, true, motionMs: 800);
    expect(r.preferBackup('a', 'b', 8), isFalse);
    expect(r.preferBackup('a', 'b', 300008), isFalse);
  });

  test('a modest gain does not displace the primary route', () {
    final r = StartupRoutes();
    for (var n = 0; n < 3; n++) {
      r..note('a', n, true, motionMs: 1000)..note('b', n, true, motionMs: 700);
    }
    expect(r.preferBackup('a', 'b', 4), isFalse);
  });

  test('a failed spare loses priority immediately', () {
    final r = StartupRoutes()..note('a', 1, false)..note('b', 2, true)
        ..note('b', 3, false);
    expect(r.preferBackup('a', 'b', 4), isFalse);
  });
  test('saved time and repeated timestamps do not imply playback', () {
    const target = Duration(seconds: 2);
    final motion = StartupMotion(target);
    expect(motion.note(Duration.zero), isFalse);
    expect(motion.note(target), isFalse);
    expect(motion.note(target), isFalse);
    expect(motion.note(const Duration(milliseconds: 2249)), isFalse);
    expect(motion.note(const Duration(milliseconds: 2250)), isTrue);
  });

  test('unready source errors survive generic follow-ups without signed URLs', () {
    final report = OpenReport(PlayEntry.manual, 2000, true, true);
    report.error('https: HTTP error 403 Forbidden /path?token=secret');
    report.error('Failed to open edl://secret');
    report.reopens++;
    report.error('connection timed out for secret');
    expect(report.summary, contains('HTTP 403'));
    expect(report.summary, contains('连接超时'));
    expect(report.summary, isNot(contains('secret')));
    expect(report.summary.split('\n'), hasLength(5));
    expect(report.summary, contains('起播重新取址 0 次'));
    expect(playerErrorKind('Could not resolve host'), 'DNS');
    expect(playerErrorKind('TLS handshake failed'), 'TLS');
    expect(playerErrorKind('MediaCodec init failed'), '硬件解码');
    expect(playerErrorKind('error opening input'), '媒体打开失败');
  });

  test('use an exact different origin for the same signed representation', () {
    const main = 'https://a.bilivideo.com/v?deadline=1234';
    const backup = 'https://b.bilivideo.com/v?deadline=1356&sig=x%2Fy%3D';
    expect(alternateTrack(main, [
      main, 'https://a.bilivideo.com/v?deadline=1999',
      'https://c.bilivideo.com/v?deadline=1001', backup,
    ], 1000), backup);
  });

  test('no host synthesis, downgrade, credentials or off-domain fallback', () {
    const main = 'https://a.bilivideo.com/v';
    expect(alternateTrack(main, [
      main, 'https://a.bilivideo.com.example.org/media',
      'http://b.bilivideo.com/v', 'https://x@a.bilivideo.com/v',
      'https://b.bilivideo.cn/v?expires=1000',
    ], 1000), main);
  });

  test('only ready unexpired matching metadata may trigger validation', () {
    final slot = NextSlot<String>();
    final ticket = slot.begin(1, 0);
    expect(slot.busy, isTrue);
    expect(slot.readyFor(1, 3), isFalse);
    expect(slot.put(ticket, 9, 'address'), isTrue);
    expect(slot.readyFor(2, 10), isFalse);
    expect(slot.readyFor(1, 10), isTrue);
    expect(slot.readyFor(1, 35000), isFalse);
    slot.clear();
    expect(slot.readyFor(1, 11), isFalse);
  });

  test('fresh metadata retry is single use and forbidden after readiness', () {
    final row = PlayAttempt(10, true)..prepared = true;
    expect(row.claimRenewal(), isTrue);
    expect(row.claimRenewal(), isFalse);
    final ready = PlayAttempt(10, true)..prepared = true..finish(PlayOutcome.ready, 12);
    expect(ready.claimRenewal(), isFalse);
    expect(PlayAttempt(10, false).claimRenewal(), isFalse);
  });

  test('cover selection alone never starts the timeout clock', () {
    final policy = EpisodePlayback();
    expect(policy.wantsPlayback(enabled: false), isFalse);
    expect(policy.wantsPlayback(enabled: true), isTrue);
    policy.tappedPlay();
    expect(policy.wantsPlayback(enabled: false), isTrue);
    expect(policy.allow(enabled: false, wifiOnly: true, wifi: false), isFalse);
    expect(policy.wantsPlayback(enabled: false), isFalse);
  });

  test('a cancelled tail has one bounded second chance per episode', () {
    final budget = PredictionBudget();
    expect(budget.claim(1000), isTrue);
    expect(budget.claim(5999), isFalse);
    expect(budget.claim(6000), isTrue);
    expect(budget.claim(50000), isFalse);
    expect(PredictionBudget().claim(50001), isTrue);
  });

  test('unavailable streams are separate from transport failures', () {
    final book = AttemptBook();
    book.add(0).finish(PlayOutcome.unavailable);
    expect(book.report, contains('无可用流 1'));
    expect(book.report, contains('失败 0'));
    expect(book.report, contains('等待 0'));
  });

  test('delayed episode resolution cannot commit after failure or departure', () async {
    final epoch = SelectionEpoch();
    final committed = <int>[];
    Future<void> resolve(Future<int?> response) async {
      final ticket = epoch.reserve();
      final cid = await response;
      if (cid != null && epoch.accepts(ticket)) committed.add(cid);
    }
    for (final newer in <int?>[3, null]) {
      final slow = Completer<int?>();
      final pending = resolve(slow.future);
      await resolve(Future<int?>.value(newer));
      slow.complete(2);
      await pending;
    }
    final leaving = Completer<int?>();
    final pending = resolve(leaving.future);
    epoch.reserve();
    leaving.complete(4);
    await pending;
    expect(committed, [3]);
  });

  test('reject malformed, expired and near-expiry speculative media', () {
    expect(validMediaAddress('https://media.test/path?deadline=1030', 1000), isFalse);
    expect(validMediaAddress('https://media.test/path?expires=oops', 1000), isFalse);
    expect(validMediaAddress('https://media.test/path?deadline=1300', 1000), isTrue);
    expect(validMediaAddress('file:///local', 1000), isFalse);
  });

  test('a late resolution cannot overtake a newer failed or successful choice', () async {
    final epoch = SelectionEpoch();
    final b = epoch.reserve();
    final c = epoch.reserve();
    expect(epoch.accepts(c), isTrue);
    expect(epoch.accepts(b), isFalse);
    epoch.reserve(); // leaving the page
    expect(epoch.accepts(c), isFalse);
    expect(epoch.accepts(b), isFalse);
  });

  test('play outcomes are terminal and rolling statistics have a fixed denominator', () {
    final book = AttemptBook();
    book.add(1, switching: true)
      ..finish(PlayOutcome.ready, 31)
      ..finish(PlayOutcome.failed);
    book.add(2, switching: true).finish(PlayOutcome.ready, 52);
    book.add(3).finish(PlayOutcome.blocked);
    expect(book.report, contains('P50 40 ms'));
    expect(book.report, contains('失败 0'));
    expect(book.report, contains('网络拦截 1'));
    for (int i = 0; i < 40; i++) {
      book.add(i).finish(PlayOutcome.abandoned);
    }
    expect(book.report, contains('离开 40'));
    expect(book.report, contains('就绪 0'));
  });

  test('prediction is single-use, scoped to account and bounded by age', () {
    final slot = NextSlot<int>();
    const key = (123, 'one');
    final first = slot.begin(key, 0);
    expect(slot.put(first, 100, 1), isTrue);
    expect(slot.take((123, 'two'), 101), isNull);
    expect(slot.take(key, 102), isNull);
    final second = slot.begin(key, 1000);
    expect(slot.put(first, 1001, 1), isFalse);
    expect(slot.put(second, 2000, 2), isTrue);
    expect(slot.take(key, 36000), isNull);
    expect(slot.put(slot.begin(key, 40000), 40001, 3), isTrue);
    expect(slot.take(key, 41000), 3);
    expect(slot.take(key, 41001), isNull);
  });

  test('foreground never waits for unfinished prefetch or accepts its late reply', () {
    final slot = NextSlot<int>();
    final ticket = slot.begin(1, 100);
    expect(slot.take(1, 101), isNull);
    expect(slot.put(ticket, 200, 1), isFalse);
    final later = slot.begin(2, 300);
    slot.clear();
    expect(slot.put(later, 301, 2), isFalse);
  });

  test('tail budget follows wall time with speed and minimum duration', () {
    expect(NextSlot.tail(60, 100, 2), isTrue);
    expect(NextSlot.tail(60, 100, 1), isFalse);
    expect(NextSlot.tail(80, 100, 1), isTrue);
    expect(NextSlot.tail(98, 100, 1), isFalse);
    expect(NextSlot.tail(20, 35, 1), isFalse);
    expect(NextSlot.tail(80, 100, double.nan), isFalse);
  });

  test('a network veto or an earlier source error cannot disable later autoplay', () {
    final policy = EpisodePlayback();
    bool next(bool? wifi) => policy.allow(enabled: true, wifiOnly: true, wifi: wifi);
    expect(next(true), isTrue);
    expect(next(false), isFalse);
    expect(next(null), isFalse);
    expect(next(true), isTrue);
    expect(next(true), isTrue);
    expect(policy.allow(enabled: false, wifiOnly: false, wifi: true), isFalse);
    expect(policy.allow(enabled: true, wifiOnly: false, wifi: null), isTrue);
  });

  test('explicit play continues across episodes, but does not bypass Wi-Fi only', () {
    final policy = EpisodePlayback();
    bool next(bool? wifi) => policy.allow(enabled: false, wifiOnly: true, wifi: wifi);
    expect(next(true), isFalse);
    policy.tappedPlay();
    expect(next(true), isTrue);
    expect(next(false), isFalse);
    expect(next(true), isFalse);
    policy.tappedPlay();
    expect(next(null), isFalse);
  });

  test('a page can detach and attach listeners during position delivery', () {
    final events = PlaybackListeners<int>();
    final received = <int>[];
    void old(int i) => received.add(-i);
    void next(int i) => received.add(i * 10);
    void first(int i) {
      received.add(i);
      events..remove(old)..add(next);
    }
    events..add(first)..add(first)..add(old)..emit(1)..emit(2)..clear()..emit(3);
    expect(received, [1, 2, 20]);
  });

  test('disposing the last player suppresses pending callbacks', () {
    final events = PlaybackListeners<int>();
    events..add((_) => events.clear())..add((_) => fail('detached player'))..emit(1);
  });

  test('address duration is consumed once and cannot cross source revisions', () {
    final pending = PendingAddress()..save(1, 10, 110);
    expect(pending.take(1, 11), isNull);
    pending.save(1, 10, 110);
    expect(pending.take(2, 10), isNull);
    pending.save(2, 11, 160);
    expect(pending.take(2, 11), 160);
    expect(pending.take(2, 11), isNull);
  });

  test('manual timing excludes the time spent reading the details page', () {
    final trace = PixelPlayback(60000, reused: false, addressMs: 120)
      ..entry = PlayEntry.manual
      ..tapAt = 59980
      ..frame(60800);
    expect(trace.tapToReadyMs, 820);
    expect(trace.requestToReadyMs, isNull);
    expect(trace.addressMs, 120);
  });

  test('history separates reused output and accepts each ready trace once', () {
    final history = PlayHistory();
    history.add(PixelPlayback(0, reused: false));
    expect(history.length, 0);
    for (var i = 1; i <= 21; i++) {
      final trace = PixelPlayback(0, reused: false)..frame(i);
      history..add(trace)..add(trace);
    }
    expect(history.length, 20);
    expect(history.report, contains('11 ms / 20 ms'));
    final reuse = PixelPlayback(100, reused: true)
      ..opening(110)..surfaceStart(115)..surfaceEnd(120)..restart(170);
    history.add(reuse);
    expect(history.length, 20);
    expect(history.report, contains('复用就绪　1 次 · 70 ms / 样本不足'));
    expect(history.report, contains('新建首帧　19 次'));
  });

  test('explain low rate, unknown rate and ineligible sources separately', () {
    expect(VodBuffer.defaultReason('https://cdn.test/1.m4s', 4000000, 1), contains('满足'));
    expect(VodBuffer.defaultReason('https://cdn.test/1.m4s', null, 1), contains('码率'));
    expect(VodBuffer.defaultReason('/tmp/clip.mp4', 9000000, 1), contains('非直连'));
  });

  int? budget({bool wifi = true, bool custom = false, bool live = false,
      String source = 'https://cdn.example/video.m4s?x=1', int? bits = 8000000,
      double speed = 1}) => VodBuffer.forwardBytes(
        wifi: wifi, custom: custom, live: live, source: source,
        bitsPerSecond: bits, speed: speed,
      );

  test('size DASH read-ahead by bitrate and speed within 4 to 8 MiB', () {
    expect(budget(bits: 4000000), isNull);
    expect(budget(), 6 * VodBuffer.mib);
    expect(budget(bits: 4000000, speed: 2), 6 * VodBuffer.mib);
    expect(budget(speed: 2), 8 * VodBuffer.mib);
    expect(budget(bits: 100000000), 8 * VodBuffer.mib);
  });

  test('respect live, cellular, custom limits and non-DASH sources', () {
    expect(budget(wifi: false), isNull);
    expect(budget(live: true), isNull);
    expect(budget(custom: true), isNull);
    for (final source in ['', '/tmp/a.m4s', 'https://a/b.mp4?x=.m4s',
        'edl://a.m4s', 'http://a/b.m4s', 'https:///b.m4s']) {
      expect(budget(source: source), isNull);
    }
    for (final bits in [null, 0, -1, 100000001]) {
      expect(budget(bits: bits), isNull);
    }
    for (final speed in [double.nan, double.infinity, 0.0, -1.0]) {
      expect(budget(speed: speed), isNull);
    }
  });

  test('total is measured from request entry without adding overlapping stages', () {
    final fresh = PixelPlayback(260, reused: false, requestStart: 100, addressMs: 150)
      ..opening(282)..frame(700)..restart(712);
    expect(fresh.requestToReadyMs, 600);
    final reuse = PixelPlayback(260, reused: true, requestStart: 100)
      ..opening(262)..surfaceStart(267)..surfaceEnd(290)..restart(620);
    expect(reuse.requestToReadyMs, 520);
    expect(reuse.frameMs, isNull);
    expect((PixelPlayback(20, reused: false)..frame(24)).requestToReadyMs, isNull);
  });

  test('quality reload and retries use a fresh network decision', () async {
    final candidate = budget();
    expect(await VodBuffer.confirm(candidate, () async => true), 6 * VodBuffer.mib);
    expect(await VodBuffer.confirm(candidate, () async => false), isNull);
    expect(await VodBuffer.confirm(candidate, () async => null), isNull);
    expect(await VodBuffer.confirm(candidate, () async => throw StateError('offline')), isNull);
    var calls = 0;
    expect(await VodBuffer.confirm(budget(custom: true), () async {
      calls++;
      return true;
    }), isNull);
    expect(calls, 0);
  });

  test('no event during a valid ten second window yields a verified zero', () {
    final trace = PixelPlayback(100, reused: false)..opening(105)..frame(180);
    expect(trace.cachePauses, isNull);
    trace.cacheState(false, 180);
    expect(trace.cachePauses, isNull);
    expect(trace.cacheSummary, '采集中');
    trace.closeCache(10200);
    expect(trace.cachePauses, 0);
    expect(trace.cacheDurationMs, 0);
    expect(trace.cacheSummary, contains('已完成'));
  });

  test('count transitions once and clamp an unfinished pause to the window', () {
    final trace = PixelPlayback(100, reused: false)
      ..opening(105)..cacheState(true, 110)..frame(200)..cacheState(false, 200)
      ..cacheState(true, 350)..cacheState(true, 400)..cacheState(false, 410)
      ..cacheState(true, 10100)..cacheState(false, 10200)..closeCache(10250);
    expect(trace.cachePauses, 2);
    expect(trace.cacheDurationMs, 160);
    expect(trace.observeCache(10201), isFalse);
  });

  test('reuse starts on restart, interruption freezes the partial result', () {
    final trace = PixelPlayback(100, reused: true)
      ..opening(105)..surfaceStart(113)..surfaceEnd(117)..restart(220)
      ..cacheState(true, 220)..closeCache(400)..cacheState(true, 450)..closeCache(10220);
    expect(trace.cacheSummary, contains('提前结束'));
    expect(trace.cacheDurationMs, 180);
    expect(trace.cachePauses, 1);
  });

  test('failed probes and unobserved windows do not report zero', () {
    final trace = PixelPlayback(100, reused: false)
      ..frame(180)..cacheState(false, 180)..cacheState(null, 220)..closeCache(10180);
    expect(trace.cacheSummary, '不可用');
    expect(trace.cachePauses, isNull);
    expect((PixelPlayback(0, reused: false)..frame(1)..closeCache(10001)).cachePauses, isNull);
  });

  late EngineSlot<int> slot;
  late List<int> released;
  late int created;
  Future<bool> yes() async => true;
  Future<int> create() async => ++created;

  setUp(() {
    released = [];
    created = 0;
    slot = EngineSlot<int>((id) async => released.add(id));
  });

  test('a pending or ready preload can be taken exactly once', () async {
    await Future.wait([slot.prepare('a', yes, create), slot.prepare('a', yes, create)]);
    await slot.prepare('a', yes, create);
    expect(created, 1);
    expect(await slot.take('a'), 1);
    slot.clear();
    expect(await slot.take('a'), isNull);
    expect(released, isEmpty);
  });

  test('do not create if power or memory guard denies', () async {
    await slot.prepare('a', () async => false, create);
    expect(created, 0);
    expect(slot.busy, isFalse);
  });

  test('guard rechecked after create and exceptions fall back', () async {
    await slot.prepare('a', () async => created == 0, create);
    expect(released, [1]);
    await slot.prepare('a', yes, () => throw StateError('native failure'));
    expect(await slot.take('a'), isNull);
    await slot.prepare('a', () => throw TimeoutException('power'), create);
    expect(slot.busy, isFalse);
  });

  test('a settings change disposes the wrong engine', () async {
    await slot.prepare('a', yes, create);
    expect(await slot.take('b'), isNull);
    expect(released, [1]);
    expect(slot.status, '配置变更');
  });

  test('background invalidates late results without disturbing a new request', () async {
    final lateEngine = Completer<int>();
    final first = slot.prepare('a', yes, () => lateEngine.future);
    await Future<void>.delayed(Duration.zero);
    slot.clear();
    await slot.prepare('b', yes, create);
    lateEngine.complete(8);
    await first;
    expect(released, [8]);
    expect(await slot.take('b'), 1);
  });

  testWidgets('expiry frees only an unclaimed engine', (tester) async {
    await slot.prepare('a', yes, create);
    await tester.pump(const Duration(seconds: 20));
    expect(released, [1]);
    expect(slot.ready, isFalse);
    expect(slot.status, '已过期');
    await slot.prepare('a', yes, create);
    expect(await slot.take('a'), 2);
    await tester.pump(const Duration(seconds: 21));
    expect(released, [1]);
  });

  test('a failed lookup retries and a stale failure cannot clear a new success', () async {
    final cache = RetryableRequest<int>();
    Future<int> load(int n) => cache.getOrStart(() async => n, (x) => x > 0);
    expect(await load(0), 0);
    expect(await load(1), 1);
    expect(await load(2), 1);
    cache.clear();
    final old = Completer<int>();
    final stale = cache.getOrStart(() => old.future, (n) => n > 0);
    expect(identical(stale, load(3)), isTrue);
    cache.clear();
    expect(await load(4), 4);
    old.complete(0);
    await stale;
    expect(await load(5), 4);
  });

  testWidgets('a native create taking 100ms is shared', (tester) async {
    final engine = Completer<int>();
    final init = slot.prepare('a', yes, () => engine.future);
    await tester.pump();
    final result = slot.take('a');
    await tester.pump(const Duration(milliseconds: 61));
    await tester.pump(const Duration(milliseconds: 39));
    engine.complete(7);
    await tester.pump();
    await init;
    expect(await result, 7);
    expect(released, isEmpty);
  });

  testWidgets('a pending permission check gets no extra time', (tester) async {
    final allowed = Completer<bool>();
    final init = slot.prepare('a', () => allowed.future, create);
    final take = slot.take('a');
    await tester.pump(const Duration(milliseconds: 61));
    expect(await take, isNull);
    allowed.complete(true);
    await tester.pump();
    await init;
    expect(created, 0);
  });

  testWidgets('normal playback never waits indefinitely for a preloader', (tester) async {
    final slow = Completer<int>();
    final init = slot.prepare('a', yes, () => slow.future);
    await tester.pump();
    final take = slot.take('a');
    await tester.pump(const Duration(milliseconds: 61));
    await tester.pump(const Duration(milliseconds: 161));
    expect(await take, isNull);
    slow.complete(3);
    await init;
    expect(released, [3]);
    expect(slot.status, '等待超时');
    expect(slot.creationMs, isNull);
  });

  test('opening is distinct from the surface and first frame, stalls overlap', () {
    final trace = PixelPlayback(10, reused: false)
      ..opening(30)
      ..opened(36)
      ..buffering(true, 38)
      ..surfaceStart(40)
      ..surfaceEnd(65)
      ..buffering(true, 66)
      ..buffering(false, 80)
      ..parameters(91)
      ..buffering(true, 100)
      ..frame(122)
      ..restart(125)
      ..frame(190);
    expect(trace.openMs, 6);
    expect(trace.surfaceMs, 25);
    expect(trace.frameMs, 112);
    expect(trace.renderMs, 31);
    expect(trace.bufferMs, 64);
    expect(trace.restartMs, 115);
  });

  test('reuse never replays an old first frame or a stale restart', () {
    final trace = PixelPlayback(210, reused: true)
      ..opening(215)
      ..restart(220)
      ..frame(221);
    expect(trace.settled, isFalse);
    trace
      ..surfaceStart(230)
      ..surfaceEnd(240)
      ..restart(290)
      ..restart(298);
    expect(trace.frameMs, isNull);
    expect(trace.bufferMs, isNull);
    expect(trace.restartMs, 80);
    expect(trace.settled, isTrue);
  });

  test('cancelled sources ignore late surface and frame events', () {
    final trace = PixelPlayback(100, reused: false)
      ..opening(110)
      ..finish(120)
      ..surfaceStart(125)
      ..surfaceEnd(135)
      ..frame(140);
    expect(trace.frameMs, isNull);
    expect(trace.surfaceMs, isNull);
  });

  test('only a successful claim carries the corresponding creation time', () async {
    await slot.prepare('a', yes, create);
    expect(await slot.take('a'), 1);
    expect(slot.status, '已命中');
    expect(slot.creationMs, isNotNull);
    expect(await slot.take('a'), isNull);
    expect(slot.status, '未预热');
    expect(slot.creationMs, isNull);
    await slot.prepare('b', () async => false, create);
    expect(await slot.take('b'), isNull);
    expect(slot.status, '系统限制');
  });

  test('late initialization after memory pressure cannot restore metrics', () async {
    final result = Completer<int>();
    final work = slot.prepare('a', yes, () => result.future);
    await Future<void>.delayed(Duration.zero);
    slot.clear('内存压力');
    result.complete(7);
    await work;
    expect(slot.status, '内存压力');
    expect(slot.creationMs, isNull);
    expect(released, [7]);
  });

  test('parameters during surface creation count only for new output', () {
    for (final reused in [false, true]) {
      final trace = PixelPlayback(10, reused: reused)
        ..parameters(11)
        ..opening(15)
        ..surfaceStart(18)
        ..parameters(20)
        ..surfaceEnd(25)
        ..parameters(29)
        ..frame(60);
      expect(trace.paramsMs, reused ? 19 : 10);
      expect(trace.renderMs, reused ? isNull : 40);
    }
  });

  test('late parameters are labeled and never invent first-frame latency', () {
    final trace = PixelPlayback(10, reused: false)
      ..opening(25)
      ..buffering(true, 30)
      ..buffering(true, 34)
      ..frame(90)
      ..parameters(99)
      ..parameters(111);
    expect(trace.openStartMs, 15);
    expect(trace.bufferStartMs, 20);
    expect(trace.bufferMs, 60);
    expect(trace.parameterTime, '89 ms（首帧后）');
    expect(trace.paramsMs, isNull);
    expect(trace.renderMs, isNull);
  });

  test('unrelated parameter changes do not rewrite startup diagnostics', () {
    final trace = PixelPlayback(0, reused: false)
      ..opening(1)
      ..frame(100)
      ..parameters(601);
    expect(trace.lateParamsMs, isNull);
    expect(trace.parameterTime, '未观测');
  });
}
