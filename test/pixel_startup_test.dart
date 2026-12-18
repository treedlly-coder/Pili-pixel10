import 'dart:async';

import 'package:PiliPlus/utils/pixel_startup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const budget = Duration(milliseconds: 25);

  test('a stalled service cannot block startup or cause a second init', () async {
    final stalled = Completer<int>();
    var calls = 0;
    final value = await PixelStartup.optional(() {
      calls++;
      return stalled.future;
    }, budget: budget);
    expect(value, isNull);
    stalled.complete(7);
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1);
  });

  test('unavailable platform services do not block the shell', () async {
    expect(await PixelStartup.optional<int>(() => throw StateError('no plugin'),
        budget: budget), isNull);
    expect(await PixelStartup.optional<int>(() async => throw StateError('late'),
        budget: budget), isNull);
  });

  test('healthy services still return their result', () async {
    expect(await PixelStartup.optional(() async => 42, budget: budget), 42);
  });
}
