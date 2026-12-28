import 'dart:async';

import 'package:PiliPlus/utils/pixel_brightness.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('PiliPixel/windowBrightness');
  final messenger = binding.defaultBinaryMessenger;
  final writes = <double>[];
  late PixelBrightness route;
  setUp(() {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    writes.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'read') return .25;
      if (call.method == 'write') writes.add((call.arguments as Map<Object?, Object?>)['level'] as double);
      return call.method == 'release' ? null : true;
    });
    route = PixelBrightness()..show();
  });
  tearDown(() {
    PixelBrightness.current?.hide();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('small dark steps, monotonic travel, symmetric motion and limits', () {
    final adjust = PixelBrightness.adjust;
    expect(adjust(.04, .02) - .04, lessThan(adjust(.64, .02) - .64));
    expect(adjust(adjust(.36, .1), -.1), closeTo(.36, 1e-10));
    expect(adjust(.81, 100), 1);
    expect(adjust(.25, -100), .01);
    for (var i = 1; i <= 100; i++) {
      expect(adjust(i / 100, .01), greaterThanOrEqualTo(adjust((i - 1) / 100, .01)));
    }
  });

  testWidgets('one frame merges deltas and ignores NaN', (tester) async {
    final id = route.generation;
    route.drag(id, double.nan, (_) {});
    for (var i = 0; i < 10; i++) {
      route.drag(id, .01, (_) {});
    }
    await tester.pump();
    expect(writes.single, closeTo(.36, 1e-8));
  });

  testWidgets('return restores only the original page and rejects stale moves', (tester) async {
    final id = route.generation;
    route.drag(id, .1, (_) {});
    await tester.pump();
    final other = PixelBrightness()..show();
    route.hide();
    route.drag(id, -.2, (_) {});
    expect(PixelBrightness.current, other);
    route.show();
    expect(writes.length, 2, reason: 'restore must be sent before show returns');
    route.drag(id, -.1, (_) {});
    await tester.pump();
    expect(writes.length, 2);
    expect(writes.last, writes.first);
  });

  testWidgets('a rejected claim recovers on input without a page change', (tester) async {
    route.hide();
    var claims = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'claim') return ++claims > 1;
      if (call.method == 'read') return .25;
      if (call.method == 'write') writes.add((call.arguments as Map<Object?, Object?>)['level'] as double);
      return true;
    });
    route.show();
    await tester.pump();
    expect(claims, 1);
    route.drag(route.generation, -.9, (_) {});
    await tester.pump();
    expect(claims, 2);
    expect(writes.single, .01);
  });

  testWidgets('pending read cannot cross a page boundary', (tester) async {
    final read = Completer<double>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'read') return read.future;
      if (call.method == 'write') writes.add(1);
      return null;
    });
    route.drag(route.generation, .2, (_) => fail('late update'));
    await tester.pump();
    route.hide();
    read.complete(.6);
    await tester.pump();
    expect(writes, isEmpty);
  });

  testWidgets('pause cancels the queued frame before resume', (tester) async {
    final id = route.generation;
    route.drag(id, .2, (_) => fail('late update'));
    route.didChangeAppLifecycleState(AppLifecycleState.paused);
    route.didChangeAppLifecycleState(AppLifecycleState.resumed);
    route.drag(id, .2, (_) => fail('stale gesture'));
    await tester.pump();
    expect(writes, isEmpty);
  });

  testWidgets('timeout leaves the window untouched and permits a later gesture', (tester) async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'read') {
        if (++calls == 1) return Completer<double>().future;
        return .25;
      }
      if (call.method == 'write') writes.add((call.arguments as Map<Object?, Object?>)['level'] as double);
      return true;
    });
    route.drag(route.generation, .2, (_) {});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(writes, isEmpty);
    route.drag(route.generation, .1, (_) {});
    await tester.pump();
    expect(writes.single, closeTo(.36, 1e-8));
  });
}
