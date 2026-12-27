import 'package:PiliPlus/plugin/pl_player/pixel_gain.dart';
import 'package:PiliPlus/utils/pixel_volume.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const high = MediaLevel(9,0,10,'A',false);
  const zero = MediaLevel(0,0,10,'A',false,true);
  bool current = true;
  var writes = 0;
  Future<MediaLevel?> run({MediaLevel? base = high, MediaLevel? result = zero,
      MediaLevel? confirm = zero, double old = .05, double gain = 1,
      bool live = true, bool interrupt = false}) {
    var reads = 0;
    return PixelGain.prepare(previous: old, gain: gain, live: live,
        valid: () => current, read: () async => ++reads == 1 ? base : confirm,
        write: (level, target) async {
          writes++;
          expect(level, base);
          expect(target, lessThanOrEqualTo(level.value * old / gain));
          if (interrupt) current = false;
          return result;
        });
  }
  setUp(() {current = true; writes = 0;});
  for (final previous in [0.0, .05]) {
    for (final gain in [1.0, 2.0, 3.0]) {
      test('fail closed for $previous to $gain', () async {
        expect(await run(old: previous, gain: gain, base: null), isNull);
        expect(await run(old: previous, gain: gain,
            base: const MediaLevel(9,0,10,'A',true)), isNull);
        expect(await run(old: previous, gain: gain, live: false), isNull);
        expect(writes, 0);
        for (final result in [null, high, const MediaLevel(0,0,10,'B',false,true),
            const MediaLevel(0,0,15,'A',false,true), const MediaLevel(0,0,10,'A',true)]) {
          expect(await run(old: previous, gain: gain, result: result), isNull);
        }
        expect(await run(old: previous, gain: gain, confirm: high), isNull);
        expect(await run(old: previous, gain: gain, confirm: null), isNull);
        expect(await run(old: previous, gain: gain), zero);
      });
    }
  }
  test('no increase of device volume on boost release', () async {
    expect(await run(old: 2), high);
    expect(writes, 0);
  });
  test('do not change a muted output', () async {
    expect(await run(base: zero, live: false), zero);
    expect(writes, 0);
  });
  test('abort on mode change while writing', () async {
    expect(await run(interrupt: true), isNull);
  });
  test('nonzero minimum does not mean mute', () async {
    const level = MediaLevel(2,2,10,'A',false);
    expect(level.silent, isFalse);
    expect(MediaLevel.parse([0,2,10,'A',false,true])?.silent, isTrue);
    expect(MediaLevel.parse([0,2,10,'A',false,false]), isNull);
    expect(await run(base: level), isNull);
    expect(writes, 0);
  });
  test('manual reduction survives interruption end', () {
    final gain = PixelGain()..select(1.8,true)..ducked = true;
    expect(gain.output,.9);
    gain.select(.2,true);
    expect(gain.output,.1);
    gain.ducked = false;
    expect(gain.output,.2);
  });
  test('disabled boost caps stale settings', () {
    expect(PixelGain.bounded(1.8,false),1);
    expect(PixelGain.bounded(double.nan,false),0);
    expect(PixelGain.bounded(3,true),2);
  });

  test('mute flag with nonzero index is not accepted for a gain increase', () async {
    const hidden = MediaLevel(9,0,10,'A',false,true);
    expect(await run(base: hidden, confirm: hidden), isNull);
    expect(writes,0);
  });
  for (final failure in ['persist', 'route', 'serial', 'none']) {
    test('preferences and device revalidation: $failure', () async {
      bool saved = false;
      final result = PixelGain.commit(
        valid: () => current,
        persist: () async {
          saved = true;
          if (failure == 'persist') throw StateError('storage');
          if (failure == 'serial') current = false;
        },
        verify: () async => failure != 'route',
        restore: () async { saved = false; },
      );
      if (failure == 'persist') {
        await expectLater(result, throwsStateError);
      } else {
        expect(await result, failure == 'none');
      }
      expect(saved, failure == 'none');
    });
  }
}
