import 'package:flutter_test/flutter_test.dart';
import 'package:PiliPlus/utils/pixel_session.dart';

PixelClip clip(int i, int seconds) => PixelClip('BV$i', i, 'title', '', null, seconds);

void main() {
  test('all budgets respect duration, speed, deduplication and queue limits', () {
    final clips = List.generate(65, (i) => clip(i + 1, 40 + i * 13));
    final s = PixelSession(1);
    for (final min in [15,30,60]) {
      s.minutes = min;
      for (final speed in [0.75,1.0,1.25,1.5,2.0]) {
        final q = s.suggest([...clips, ...clips], speed, offset: 56);
        expect(q.length, inInclusiveRange(1,6));
        expect(q.map((v) => v.bvid).toSet().length, q.length);
        expect(q.fold<int>(0, (t,v) => t + s.remaining(v)), lessThanOrEqualTo(min * 60 * speed));
      }
    }
  });
  test('partial progress, completed clips, and empty plans', () {
    final s = PixelSession(2)..minutes = 15;
    final a = clip(1, 1000);
    expect(s.suggest([a], 1), isEmpty);
    s.remember(a, 100);
    expect(s.suggest([a,a], 1), [a]);
    s.complete(a);
    s.remember(a, 999);
    expect(s.resume, isNull);
    expect(s.suggest([a,clip(0,123),clip(2,0)], 1), isEmpty);
  });
  test('only the original account, video and part can advance', () {
    final s = PixelSession(3)..queue.addAll([clip(1,100),clip(2,200)]);
    final r = PixelRun(s);
    expect(r.matches(3,'BV1',1), isTrue);
    expect(r.matches(4,'BV1',1), isFalse);
    expect(r.matches(3,'BV1',2), isFalse);
    s.complete(r.current);
    expect(s.queue.single, same(r.clips.last));
    r.index++;
    expect(r.hasNext, isFalse);
    expect(r.matches(3,'BV1',1), isFalse);
  });
}