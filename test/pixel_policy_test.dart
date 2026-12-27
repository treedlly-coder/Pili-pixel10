import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/utils/pixel_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only the displayed complete batch can publish initial timing', () {
    final t = FeedMeasurement()..sent = 20..network = 50;
    expect(t.eligible(true, false), isFalse);
    t.parse = 0;
    expect(t.eligible(false, false), isFalse);
    expect(t.eligible(true, true), isFalse);
    expect(t.eligible(true, false), isTrue);
  });

  test('first page order is fixed before dispatch, including failed refresh', () {
    final queue = FeedSnapshotQueue();
    final staged = <void Function()>[];
    final writes = <String>[];
    final a = queue.begin(staged.add);
    final b = queue.begin(staged.add);
    b(() => writes.add('B'));
    a(() => writes.add('A'));
    expect(staged, hasLength(1));
    staged.removeLast()();
    final c = queue.begin(staged.add);
    queue.begin(staged.add); // D fails before staging.
    c(() => writes.add('C'));
    expect(staged, isEmpty);
    expect(writes, ['B']);
  });

  test('logout, filter changes and non-App switches cancel deferred writes', () {
    final queue = FeedSnapshotQueue();
    final staged = <void Function()>[];
    queue.begin(staged.add)(() => fail('invalidated'));
    queue.invalidate();
    staged.removeLast()();
    queue.begin(staged.add)(() => fail('superseded after publication'));
    queue.begin(staged.add);
    staged.removeLast()();
  });

  test('the snapshot limit is measured in UTF-16 code units', () {
    String? encode(String title) => PixelPolicy.boundedSnapshot(
      1, 2, [{'card_goto': 'av', 'title': title}],
    );
    final room = PixelPolicy.maxSnapshotLength - encode('')!.length;
    final title = '中' * (room - 2) + '🎬';
    expect(encode(title)!.length, PixelPolicy.maxSnapshotLength);
    expect(encode(title + '中'), isNull);
  });

  test('feed skips corrupt or filtered entries without losing later videos', () {
    final data = [null, 'bad', {'id': '3'}, {'id': 7}, {'id': 'no'}, {'id': '8'}];
    final cards = PixelPolicy.decodeCards<int>(data, (m) => int.parse(m['id'] as String));
    expect(cards.toList(), [3, 8]);
    expect(PixelPolicy.decodeCards<int>(data, (_) => null), isEmpty);
  });

  test('snapshot encodes each entry once and respects exact JSON boundaries', () {
    var calls = 0;
    final data = PixelPolicy.boundedSnapshot(1, 2, List.generate(10,
        (i) => {'card_goto': 'av', 'title': _Counter(() => calls++)}));
    expect(calls, 8);
    expect(PixelPolicy.readFeed<String>(data, 3, 1, (v) => v['title'] as String).items.length, 8);
    String? snapshot(int size) =>
        PixelPolicy.boundedSnapshot(1, 2, [{'card_goto': 'av', 'title': 'x' * size}]);
    final max = PixelPolicy.maxSnapshotLength - snapshot(0)!.length;
    expect(snapshot(max)!.length, PixelPolicy.maxSnapshotLength);
    expect(snapshot(max + 1), isNull);
  });

  test('tiny scroll samples do not present misleading percentages or tails', () {
    final sample = ScrollSample()..start(0, 120);
    for (var i = 0; i < 8; i++) {
      sample.frame(i, 1000, i == 0 ? 33000 : 2000);
    }
    expect(sample.report, contains('样本不足'));
    expect(sample.report, contains('超过 32 ms 共 1 帧'));
    expect(sample.report, isNot(contains('%')));
    expect(sample.report, isNot(contains('P99')));
    for (var i = 8; i < 60; i++) {
      sample.frame(i, 1000, 1000);
    }
    expect(sample.report, contains('1.7%'));
  });

  test('skip oversized cards without losing subsequent valid entries', () {
    final large = {'card_goto': 'av', 'title': 'x' * PixelPolicy.maxSnapshotLength};
    final valid = {'card_goto': 'av', 'title': 'ok'};
    expect(PixelPolicy.boundedSnapshot(12, 0, [large]), isNull);
    final data = PixelPolicy.boundedSnapshot(12, 0, [large, valid]);
    expect(PixelPolicy.readFeed<String>(data, 3599000, 12,
        (item) => item['title'] as String).items, ['ok']);
    expect(PixelPolicy.readFeed<String>(data, 3600000, 12,
        (item) => item['title'] as String).items, isEmpty);
  });

  test('only an automatic empty refresh can preserve a visible snapshot', () {
    for (var mask = 0; mask < 16; mask++) {
      expect(PixelPolicy.keepSnapshot(snapshot: mask.isOdd, manual: mask & 2 != 0,
          hasVisible: mask & 4 != 0, count: mask & 8), mask == 5);
    }
  });
  test('request clean frame multiples, including NTSC and speed changes', () {
    for (final fps in [23.976, 24.0]) {
      expect(PixelPolicy.rate(fps, 1), 120);
    }
    for (final fps in [29.97, 30.0, 59.94, 60.0]) {
      expect(PixelPolicy.rate(fps, 1), 60);
    }
    expect(PixelPolicy.rate(60, 2), 120);
    expect(PixelPolicy.rate(24, 2), 0);
    expect(PixelPolicy.rate(24, 1.25), 60);
    for (final fps in [0.0, 25.0, 48.0, 50.0, double.nan, double.infinity]) {
      expect(PixelPolicy.rate(fps, 1), 0);
    }
  });

  test('preserve preference among supported formats and retain fallback', () {
    const pref = [VideoDecodeFormatType.AVC, VideoDecodeFormatType.AV1];
    expect(PixelPolicy.order(pref, {}), pref);
    expect(PixelPolicy.order(pref, {'AV1', 'AVC'}).first, pref.first);
    expect(PixelPolicy.order(pref, {'HEVC'}), [VideoDecodeFormatType.HEVC, ...pref]);
    expect(PixelPolicy.order(pref, {'AV1'}).first, pref.last);
  });

  test('no cross-account, expired or future home snapshots', () {
    expect(PixelPolicy.validSnapshot(3599999, 0, 9, 9), isTrue);
    expect(PixelPolicy.validSnapshot(3600000, 0, 9, 9), isFalse);
    expect(PixelPolicy.validSnapshot(100, 0, 9, 0), isFalse);
    expect(PixelPolicy.validSnapshot(100, 101, 9, 9), isFalse);
  });

  test('snapshot is isolated by account and clock before decoding', () {
    const raw = '{"mid":42,"at":10,"items":[{"card_goto":"av"}]}';
    int? reject(Map<String, dynamic> _) => throw StateError('cannot decode');
    expect(PixelPolicy.readFeed<int>(raw, 10, 8, reject).reason, '账号不同');
    expect(PixelPolicy.readFeed<int>(raw, 9, 42, reject).reason, '时间异常');
    expect(PixelPolicy.readFeed<int>(raw, 3600010, 42, reject).reason, '已过期');
    expect(PixelPolicy.readFeed<int>('{', 10, 42, reject).items, isEmpty);
    expect(PixelPolicy.readFeed<int>('x' * 32769, 10, 42, reject).items, isEmpty);
    expect(PixelPolicy.readFeed<int>(null, 10, 42, reject).reason, '无快照');
  });

  test('malformed, filtered and non-video cards cannot displace good cards', () {
    const raw = '{"mid":42,"at":0,"items":[null,{"card_goto":"av","id":"bad"},'
        '{"card_goto":"av","id":1},{"card_goto":"av","id":2},{"card_goto":"ad_av","id":3}]}';
    final result = PixelPolicy.readFeed<int>(raw, 2000000, 42, (card) {
      final id = card['id'] as int;
      return id == 1 ? null : id;
    });
    expect(result.items, [2]);
  });

  test('an active scroll keeps its prefix and skips repeated IDs', () {
    final shown = ['a', 'b'];
    final result = PixelPolicy.joinFeed(shown, ['b','c','c','x','x'], (v) => v == 'x' ? null : v);
    expect(result, ['a','b','c','x','x']);
    expect(shown, ['a','b']);
  });

  test('system handles root and direct exit, other tabs return to first', () {
    expect(PixelPolicy.systemBack(0, false), isTrue);
    expect(PixelPolicy.systemBack(2, false), isFalse);
    expect(PixelPolicy.systemBack(2, true), isTrue);
  });

  test('do not skip an optional request when it can change quality', () {
    expect(PixelPolicy.canDeferQuality(116, [116, 80], 112), isTrue);
    expect(PixelPolicy.canDeferQuality(80, [116, 80], 112), isTrue);
    expect(PixelPolicy.canDeferQuality(80, [116, 32], 80), isFalse);
    expect(PixelPolicy.canDeferQuality(64, [116, 80], 32), isFalse);
    expect(PixelPolicy.canDeferQuality(112, [116, 80], 64), isTrue);
    expect(PixelPolicy.canDeferQuality(null, [116], 80), isFalse);
  });

  test('grid covers share size buckets with bounded decoding', () {
    expect(PixelPolicy.thumbnailHeight(269), 272);
    expect(PixelPolicy.thumbnailHeight(270), 272);
    expect(PixelPolicy.thumbnailHeight(1800), 360);
    expect(PixelPolicy.thumbnailHeight(0), 16);
  });

  test('frame batches count only the scroll window at the sampled rate', () {
    final sample = ScrollSample()
      ..start(100, 120)
      ..stop(200)
      ..start(300, 60)
      ..stop(400)
      ..frame(90, 30000, 30000)
      ..frame(100, 8200, 8100)
      ..frame(170, 9000, 7000)
      ..frame(250, 20000, 20000)
      ..frame(330, 9000, 12000)
      ..frame(350, 2000, 18000)
      ..frame(420, 50000, 50000);
    expect(sample.frames, 4);
    expect(sample.slow, 2);
  });

  test('invalid refresh rates use 60 Hz and repeated starts are harmless', () {
    final sample = ScrollSample()
      ..stop(0)
      ..start(5, double.nan)
      ..start(6, 120)
      ..frame(10, 10000, 12000)
      ..stop(20)
      ..stop(30)
      ..frame(25, 50000, 50000);
    expect(sample.frames, 1);
    expect(sample.slow, 0);
  });

  test('120 Hz transition does not change the budget of earlier frames', () {
    final sample = ScrollSample()
      ..start(100, 60)
      ..refresh(150, double.nan)
      ..refresh(200, 119.98)
      ..refresh(210, 120)
      ..stop(300)
      ..frame(199, 12000, 13000)
      ..frame(200, 12000, 13000)
      ..frame(230, 1000, 9000)
      ..frame(301, 50000, 50000);
    expect(sample.frames, 3);
    expect(sample.uiSlow, 1);
    expect(sample.rasterSlow, 2);
    expect(sample.slow, 2);
    expect(sample.report, contains('60Hz 1 帧'));
    expect(sample.report, contains('120Hz 2 帧'));
  });

  test('independent UI and raster percentiles use nearest ranks', () {
    final sample = ScrollSample()..start(0, 120);
    for (int i = 1; i <= 100; i++) {
      sample.frame(i, i * 100, (101 - i) * 200);
    }
    expect(sample.report, contains('9.50 / 9.90 ms'));
    expect(sample.report, contains('19.00 / 19.80 ms'));
    expect(sample.report, equals(sample.report));
  });

  test('bounded diagnostics evict old time, rate and slow counters together', () {
    final sample = ScrollSample();
    expect(sample.report, contains('—'));
    sample
      ..start(0, 120)
      ..frame(1, 15000, 16000)
      ..refresh(2, 60);
    for (int i = 0; i < ScrollSample.capacity; i++) {
      sample.frame(i + 2, 2000, 4000);
    }
    expect(sample.frames, ScrollSample.capacity);
    expect(sample.slow + sample.uiSlow + sample.rasterSlow, 0);
    expect(sample.report, isNot(contains('120Hz')));
  });

  test('first observation starts sampling, rate switch applies to its own frame', () {
    final sample = ScrollSample()
      ..observe(100, 60)
      ..observe(200, 120)
      ..stop(300)
      ..observe(410, 60)
      ..frame(100, 11000, 1000)
      ..frame(200, 11000, 1000)
      ..frame(350, 99000, 99000)
      ..frame(410, 11000, 1000);
    expect(sample.frames, 3);
    expect(sample.slow, 1);
    expect(sample.report, contains('60Hz 2 帧'));
  });
}

class _Counter {
  _Counter(this.onEncode);
  final void Function() onEncode;
  String toJson() {
    onEncode();
    return '推荐 "封面"';
  }
}
