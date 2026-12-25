import 'package:PiliPlus/utils/pixel_interaction.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('suppress duplicated ticks, never replay a dropped effect', () {
    final gate = PixelTouchGate();
    bool tap(String event, int ms) => gate.allow(event, ms, enabled: true, resumed: true);
    expect(tap('soft', 0), isTrue);
    expect(tap('soft', 74), isFalse);
    expect(tap('soft', 75), isTrue);
    expect(tap('tick', 90), isFalse);
    expect(tap('tick', 111), isTrue);
  });

  test('disabled and background events do not consume a tap', () {
    final gate = PixelTouchGate();
    expect(gate.allow('tick', 1, enabled: false, resumed: true), isFalse);
    expect(gate.allow('tick', 2, enabled: true, resumed: false), isFalse);
    expect(gate.allow('tick', 3, enabled: true, resumed: true), isTrue);
  });

  test('no haptic on tap, jitter, cancel or a new short drag', () {
    final ticks = PixelSeekTicks();
    expect(ticks.move(100, 0), isFalse);
    ticks.start(14, 0);
    expect(ticks.move(16, 500), isFalse);
    expect(ticks.move(29, 501), isTrue);
    expect(ticks.move(28, 800), isFalse);
    ticks.stop();
    expect(ticks.move(200, 1000), isFalse);
    ticks.start(200, 1100);
    expect(ticks.move(201, 1300), isFalse);
  });

  test('fast seeks emit at most one tick per 150 ms in either direction', () {
    final ticks = PixelSeekTicks()..start(0, 10);
    expect(ticks.move(60, 159), isFalse);
    expect(ticks.move(70, 160), isTrue);
    expect(ticks.move(90, 161), isFalse);
    expect(ticks.move(55, 310), isTrue);
    expect(ticks.move(40, 460), isTrue);
  });

  test('respect asymmetric, scaled and absent Android back insets', () {
    expect(inSystemBackArea(12, 400, 12, 18), isTrue);
    expect(inSystemBackArea(382, 400, 12, 18), isTrue);
    expect(inSystemBackArea(190.5, 200, 6, 9), isFalse);
    expect(inSystemBackArea(0, 400, 0, 0), isFalse);
    expect(inSystemBackArea(400, 400, 0, 0), isFalse);
  });
}
