import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:PiliPlus/utils/pixel_volume.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const wire = MethodChannel('PiliPixel/mediaVolume');
  final bus = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late PixelVolume bridge;
  late List<MethodCall> calls;
  late List<Object> level;
  late List<double> values;
  late Object owner;
  Future<Object?> Function(MethodCall)? writer;
  List<MethodCall> writes() => calls.where((c) => c.method == 'write').toList();
  setUp(() {
    bridge = PixelVolume();
    writer = null;
    calls = [];
    values = [];
    owner = Object();
    level = [5, 0, 10, 'speaker', false, false];
    bus.setMockMethodCallHandler(wire, (call) async {
      calls.add(call);
      if (call.method == 'read') return level;
      if (call.method == 'write' && writer != null) return writer!(call);
      return null;
    });
  });
  tearDown(() {
    bridge.detach(owner);
    bus.setMockMethodCallHandler(wire, null);
  });
  Future<void> mount(WidgetTester t) async {
    bridge.attach(owner, values.add);
    bridge.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await t.pump();
    expect(values.last, .5);
  }

  test('release boost before increasing device volume', () {
    const base = MediaLevel(3,0,10,'speaker',false);
    expect(MediaLevel.handoff(base, 2, 1), (target: .6, reducePlayerFirst: true));
    expect(MediaLevel.handoff(base, .5, 1), (target: .15, reducePlayerFirst: false));
  });
  test('no conversion on zero player gain or missing output', () {
    const base = MediaLevel(3,0,10,'speaker',false);
    expect(MediaLevel.handoff(base, 1, 0), isNull);
    expect(MediaLevel.handoff(null, 1, 1), isNull);
    expect(MediaLevel.handoff(base, double.nan, 1), isNull);
  });
  test('muted output remains muted when releasing boost', () {
    const base = MediaLevel(0,0,15,'speaker',false);
    expect(MediaLevel.handoff(base, 2, .1)?.target, 0);
  });
  test('normalizes nonzero minimum and clips to actual steps', () {
    const sample = MediaLevel(6, 2, 10, 'music', false);
    expect(sample.value, .5);
    expect(sample.indexOf(-1), 2);
    expect(sample.indexOf(.56), 6);
    expect(sample.indexOf(1.5), 10);
  });
  test('rejects invalid readings and empty routes', () {
    for (final raw in [null, [0,0,0,'x',false, false], [12,0,10,'x',false, false],
      [3,0,10,'',false], [0,-1,1,'x',false], [1,0,2,'id',null]]) {
      expect(MediaLevel.parse(raw), isNull);
    }
  });
  test('no write on fixed device or non-finite request', () async {
    await PixelVolume.write(const MediaLevel(5,0,10,'a',true), 1);
    await PixelVolume.write(const MediaLevel(5,0,10,'a',false), double.nan);
    expect(writes(), isEmpty);
  });
  test('failed read returns unknown, not mute or maximum', () async {
    bus.setMockMethodCallHandler(wire, (_) async => throw PlatformException(code:'gone'));
    expect(await PixelVolume.read(), isNull);
  });
  testWidgets('substep drag rounds back to external key value', (t) async {
    await mount(t);
    bridge.request(.51);
    level[0] = 6;
    await t.pump(const Duration(milliseconds: 150));
    expect(writes(), isEmpty);
    expect(values.last, .6);
    bridge.detach(owner);
  });
  testWidgets('latest owner receives changes and restores underlying page', (t) async {
    await mount(t);
    final front = Object();
    final second = <double>[];
    level[0] = 4;
    bridge.attach(front, second.add);
    await t.pump();
    expect(values.last, .5);
    expect(second.single, .4);
    bridge.detach(front);
    await t.pump();
    expect(values.last, .4);
    bridge.detach(owner);
    expect(calls.last.arguments, false);
  });
  testWidgets('coalesces in-flight writes and preserves last drag', (t) async {
    await mount(t);
    final first = Completer<Object?>();
    writer = (_) => first.future;
    bridge.request(.6);
    bridge.request(.7);
    bridge.request(.8);
    first.complete([6,0,10,'speaker',false, false]);
    await t.pump();
    expect(writes().map((e) => e.arguments['value']), [.6,.8]);
    bridge.detach(owner);
  });
  testWidgets('changed output invalidates pending target', (t) async {
    await mount(t);
    final first = Completer<Object?>();
    writer = (_) => first.future;
    bridge.request(.65);
    bridge.request(.99);
    first.complete([2,0,10,'headphones',false, false]);
    await t.pump();
    expect(writes().single.arguments['route'], 'speaker');
    expect(values.last, .2);
    bridge.detach(owner);
  });
  testWidgets('paused player never replays old writes on resume', (t) async {
    await mount(t);
    final first = Completer<Object?>();
    writer = (_) => first.future;
    bridge.request(.7);
    bridge.request(.9);
    bridge.didChangeAppLifecycleState(AppLifecycleState.paused);
    bridge.request(1);
    first.complete([7,0,10,'speaker',false, false]);
    await t.pump();
    level[0] = 3;
    bridge.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await t.pump();
    expect(writes().length, 1);
    expect(values.last, .3);
    bridge.detach(owner);
  });
  testWidgets('120 requests leave at most one write in flight', (t) async {
    await mount(t);
    final gate = Completer<void>();
    int concurrent = 0;
    int peak = 0;
    writer = (call) async {
      concurrent++;
      if (concurrent > peak) peak = concurrent;
      await gate.future;
      level[0] = ((call.arguments['value'] as double) * 10).round();
      concurrent--;
      return level;
    };
    for (var i = 1; i <= 120; i++) {
      bridge.request(i / 120);
    }
    gate.complete();
    await t.pump();
    await t.pump(const Duration(milliseconds: 130));
    expect(peak, 1);
    expect(writes().length, 2);
    expect(values.last, 1);
    bridge.detach(owner);
  });
  testWidgets('removing inactive owner does not detach the front', (t) async {
    await mount(t);
    final front = Object();
    final second = <double>[];
    bridge.attach(front, second.add);
    bridge.detach(owner);
    await t.pump();
    level[0] = 7;
    unawaited(bridge.refresh());
    await t.pump();
    expect(second.last, .7);
    expect(calls.any((c) => c.method == 'watch' && c.arguments == false), isFalse);
    bridge.detach(front);
  });
  testWidgets('removing last owner cancels pending reads', (t) async {
    await mount(t);
    bridge.request(.49);
    bridge.detach(owner);
    final count = calls.length;
    await t.pump(const Duration(seconds:1));
    expect(calls.length, count);
    expect(writes(), isEmpty);
  });

  Future<void> event(String method, Object? data) async {
    await bus.handlePlatformMessage(wire.name,
        wire.codec.encodeMethodCall(MethodCall(method, data)), (_) {});
  }
  for (final inFlight in [true, false]) {
    testWidgets('external key wins during drag, pending=$inFlight', (t) async {
      await mount(t);
      bridge.beginTouch();
      await t.pump();
      final gate = Completer<Object?>();
      writer = (_) => gate.future;
      bridge.request(inFlight ? .8 : .51);
      if (inFlight) bridge.request(.9);
      level[0] = 2;
      await event('state', level);
      await t.pump();
      expect(values.last,.2);
      expect(bridge.request(.95),isFalse);
      gate.complete([8,0,10,'speaker',false,false]);
      await t.pump(const Duration(milliseconds: 140));
      expect(values.last,.2);
      expect(writes().length,inFlight ? 1 : 0);
      bridge.endTouch();
      expect(bridge.request(.21),isTrue);
      bridge.detach(owner);
    });
  }
  testWidgets('native interrupt stops the same slider contact', (t) async {
    await mount(t);
    bridge.beginTouch();
    await event('interrupt',null);
    await t.pump();
    expect(bridge.request(.96),isFalse);
    expect(writes(),isEmpty);
    bridge.endTouch();
    bridge.detach(owner);
  });
  testWidgets('fixed output refuses optimistic values and redundant reads', (t) async {
    await mount(t);
    level[4] = true;
    await bridge.refresh();
    calls.clear();
    for (var i = 0; i < 20; i++) {
      expect(bridge.request(.7),isFalse);
    }
    expect(calls,isEmpty);
    expect(values.last,.5);
    bridge.detach(owner);
  });
  testWidgets('sync after direct mode write uses fresh device index', (t) async {
    await mount(t);
    bridge.reconcile(const MediaLevel(2,0,10,'speaker',false));
    writer = (_) async => level;
    bridge.request(.5);
    await t.pump();
    expect(writes().single.arguments['seen'][0],2);
    bridge.detach(owner);
  });
}
