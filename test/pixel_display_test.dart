import 'dart:async';

import 'package:PiliPlus/pages/setting/pages/display_mode.dart';
import 'package:PiliPlus/utils/pixel_display.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('PiliNara');
  const low = '#1 1080x2424 @ 60Hz';
  const high = '#2 1080x2424 @ 119Hz';
  const auto = DisplaySnapshot.auto;
  final bus = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> changes;
  late List<String> saved;
  late String preference;
  late String window;
  late bool failSave;
  Completer<void>? hold;
  Map<String, Object> snapshot() => {
    'modes': [low, high],
    'selected': window,
    'active': low,
    'available': [auto, low, high].contains(window),
    'actual': 60.0,
    'request': 0.0,
    'preferred': window == auto ? 0 : window == high ? 2 : 1,
    'reason': window == auto ? 'system' : 'manual',
    'writes': 3,
    'duplicates': 2,
  };

  // Create the queue inside the test's own zone. A Future initialized
  // in setUp would post its first callback outside the widget test clock.
  PixelDisplay newController() => PixelDisplay(() => preference, (value) async {
      if (failSave) throw StateError('disk');
      saved.add(value);
      preference = value;
    });

  setUp(() {
    saved = [];
    changes = [];
    preference = window = auto;
    hold = null;
    failSave = false;
    bus.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'pixelDisplay') return snapshot();
      final mode = call.arguments as String;
      changes.add('${call.method} $mode');
      if (call.method == 'pixelDisplaySet') {
        if (mode == 'invalid') return false;
      }
      window = mode;
      // Native writes synchronously. Only delay the method reply.
      if (mode == high && call.method == 'pixelDisplaySet') await hold?.future;
      return true;
    });
  });
  tearDown(() => bus.setMockMethodCallHandler(channel, null));

  test('8601 label is restored verbatim without rewriting settings', () async {
    final controller = newController();
    preference = high;
    await controller.restore();
    expect(auto, '#0 0x0 @ 0Hz');
    expect(window, high);
    expect(changes, ['pixelDisplayRestore $high']);
    final current = (await controller.inspect())!;
    expect(current.selected, high);
    expect(current.active, low);
    expect(current.report, contains('60.00 Hz'));
    expect(current.report, contains('模式 #2'));
    expect(saved, isEmpty);
  });

  test('stale display and failed persistence leave old choice in force', () async {
    final controller = newController();
    expect(await controller.select(low), isTrue);
    expect(await controller.select('invalid'), isFalse);
    expect(window, low);
    failSave = true;
    expect(await controller.select(high), isFalse);
    expect(window, low);
    expect(saved, [low]);
    failSave = false;
    expect(await controller.select(auto), isTrue);
    expect(window, auto);
  });

  test('late work cannot overwrite a newer manual or automatic selection', () async {
    final controller = newController();
    final gate = hold = Completer<void>();
    final first = controller.select(high);
    await Future<void>.delayed(Duration.zero);
    expect(changes.first, 'pixelDisplaySet $high');
    final second = controller.select(low);
    final third = controller.select(auto);
    gate.complete();
    expect(await Future.wait([first, second, third]), [false, false, true]);
    expect(saved, isEmpty);
    expect(window, auto);
    expect(await controller.select(low), isTrue);
    await controller.restore();
    expect(changes.last, 'pixelDisplaySet $low');
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle(
      const Duration(milliseconds: 50),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 4),
    );
  }

  testWidgets('opening, refreshing and leaving only inspect the display', (t) async {
    final controller = newController();
    await t.pumpWidget(MaterialApp(home: SetDisplayMode(controller: controller)));
    await settle(t);
    expect(find.text(high), findsOneWidget);
    await t.tap(find.byTooltip('刷新屏幕信息'));
    await settle(t);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(milliseconds: 250));
    expect(changes, isEmpty);
    expect(saved, isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('an accepted choice survives leaving without a stale widget update', (t) async {
    final controller = newController();
    final gate = hold = Completer<void>();
    await t.pumpWidget(MaterialApp(home: SetDisplayMode(controller: controller)));
    await settle(t);
    await t.tap(find.text(high));
    await t.pump();
    await t.pumpWidget(const SizedBox());
    gate.complete();
    await settle(t);
    expect(saved, [high]);
    expect(changes, ['pixelDisplaySet $high']);
    expect(t.takeException(), isNull);
  });

  testWidgets('late native result is followed by FIFO restoration', (t) async {
    final controller = newController();
    final gate = hold = Completer<void>();
    bool? completed;
    unawaited(controller.select(high).then<void>((value) { completed = value; }));
    await t.pump();
    expect(changes, ['pixelDisplaySet $high']);
    await t.pump(const Duration(milliseconds: 1100));
    expect(completed, isFalse);
    expect(changes, ['pixelDisplaySet $high', 'pixelDisplayRestore $auto']);
    gate.complete();
    await t.pump();
    expect(window, auto);
    expect(saved, isEmpty);
  });

  testWidgets('a missing legacy mode can explicitly be cleared', (t) async {
    final controller = newController();
    preference = window = '#4 1440x3120 @ 120Hz';
    await t.pumpWidget(MaterialApp(home: SetDisplayMode(controller: controller)));
    await settle(t);
    expect(find.textContaining('原模式不可用'), findsOneWidget);
    await t.tap(find.text('自动'));
    await settle(t);
    expect(saved, [auto]);
    expect(window, auto);
  });

  test('reopening waits for the last page to finish rollback', () async {
    final controller = newController();
    preference = window = low;
    final gate = hold = Completer<void>();
    failSave = true;
    final writing = controller.select(high);
    await Future<void>.delayed(Duration.zero);
    final reading = controller.readSettings();
    gate.complete();
    expect(await writing, isFalse);
    expect((await reading)?.selected, low);
    expect(window, low);
  });

  test('resume only requests native reattachment after the first frame', () async {
    final controller = newController();
    preference = low;
    await controller.reattach();
    expect(changes, isEmpty);
    await controller.restore();
    await controller.reattach();
    expect(changes, ['pixelDisplayRestore $low', 'pixelDisplayAttach $low']);
    expect(saved, isEmpty);
  });

  test('a detached or malformed host cannot block diagnostics or write a preference', () async {
    final controller = newController();
    bus.setMockMethodCallHandler(channel, (call) async => null);
    expect(await controller.inspect(), isNull);
    expect(await controller.select(low), isFalse);
    expect(saved, isEmpty);
  });
}
