import 'dart:async';

import 'package:PiliPlus/common/widgets/video_card/feed_card_target.dart';
import 'package:PiliPlus/pages/rcmd/feed_layout.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'changing viewport height relayouts the feed without rebuilding its delegates',
    (tester) async {
      final viewport = ValueNotifier(const Size(360, 440));
      final widths = <double>[];
      const marker = Key('viewport');

      Widget page() => Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: ValueListenableBuilder<Size>(
            valueListenable: viewport,
            builder: (_, size, child) =>
                SizedBox.fromSize(size: size, child: child),
            child: FeedWidthBuilder(
              builder: (width) {
                widths.add(width);
                return const SizedBox.expand(key: marker);
              },
            ),
          ),
        ),
      );

      await tester.pumpWidget(page());
      for (var i = 1; i <= 12; i++) {
        viewport.value = Size(360, 440.0 + i * 4);
        await tester.pump();
        expect(tester.getSize(find.byKey(marker)), viewport.value);
      }
      expect(widths, [360]);
      viewport.value = const Size(400, 488);
      await tester.pump();
      expect(widths, [360, 400]);
      await tester.pumpWidget(page()); // A fresh builder at the same width.
      expect(widths, [360, 400, 400]);
      await tester.pumpWidget(const SizedBox());
      viewport.dispose();
    },
  );

  Widget card({
    required Future<void> Function() tap,
    VoidCallback? hold,
    bool reduced = false,
    bool active = true,
    Widget? menu,
    int id = 1,
  }) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: TickerMode(
        enabled: active,
        child: Material(
          child: ListView(
            children: [
              FeedCardTarget(
                key: ValueKey(id),
                onTap: tap,
                onLongPress: hold ?? () {},
                menu: menu,
                child: const SizedBox(height: 200),
              ),
              const SizedBox(height: 1600),
            ],
          ),
        ),
      ),
    ),
  );

  final target = find.byType(FeedCardTarget);
  double scale(WidgetTester tester) => tester
      .widget<ScaleTransition>(
        find.descendant(of: target, matching: find.byType(ScaleTransition)),
      )
      .scale
      .value;

  testWidgets(
    'press scales only content, dispatches a single tap immediately and restores size',
    (tester) async {
      int taps = 0;
      await tester.pumpWidget(
        card(
          tap: () async {
            taps++;
          },
        ),
      );
      final bounds = tester.getRect(target);
      final gesture = await tester.startGesture(bounds.center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(scale(tester), closeTo(.985, .00001));
      expect(tester.getRect(target), bounds);
      await gesture.up();
      expect(taps, 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      expect(scale(tester), 1);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.hourglass_top_rounded), findsNothing);
    },
  );

  testWidgets('scroll, raw cancel and long press do not dispatch taps', (
    tester,
  ) async {
    int holds = 0;
    await tester.pumpWidget(
      card(tap: () async => fail('unexpected tap'), hold: () => holds++),
    );
    final cancel = await tester.startGesture(tester.getCenter(target));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 42));
    expect(scale(tester), lessThan(1));
    await cancel.cancel();
    await tester.pump();
    expect(scale(tester), 1);
    await tester.longPress(target);
    await tester.pumpAndSettle();
    expect(holds, 1);
    final scroll = await tester.startGesture(tester.getCenter(target));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    await scroll.moveBy(const Offset(0, -38));
    await tester.pump();
    expect(scale(tester), 1);
    await scroll.up();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'reduced motion interrupts a press and prevents further scale changes',
    (tester) async {
      Future<void> tap() async {}
      await tester.pumpWidget(card(tap: tap));
      final first = await tester.startGesture(tester.getCenter(target));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      expect(scale(tester), lessThan(1));
      await tester.pumpWidget(card(tap: tap, reduced: true));
      expect(scale(tester), 1);
      await first.up();
      final other = await tester.startGesture(tester.getCenter(target));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(scale(tester), 1);
      await other.up();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'a slow lookup shows a bounded hint; stale completions cannot clear newer work',
    (tester) async {
      final pending = <Completer<void>>[];
      Future<void> open() {
        final completion = Completer<void>();
        pending.add(completion);
        return completion.future;
      }

      final hint = find.byIcon(Icons.hourglass_top_rounded);
      await tester.pumpWidget(card(tap: open, reduced: true));
      await tester.tap(target);
      await tester.pump(const Duration(milliseconds: 299));
      expect(hint, findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
      expect(hint, findsOneWidget);
      await tester.tap(target);
      await tester.pump(const Duration(milliseconds: 300));
      pending.first.complete();
      await tester.pump();
      expect(hint, findsOneWidget);
      pending.last.complete();
      await tester.pump();
      expect(hint, findsNothing);
      await tester.tap(target);
      await tester.pump(const Duration(seconds: 1));
      expect(hint, findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(hint, findsNothing);
      expect(pending.last.isCompleted, isFalse);
      await tester.tap(target);
      await tester.pumpWidget(card(tap: open, id: 2));
      await tester.pump(const Duration(milliseconds: 400));
      expect(hint, findsNothing);
      expect(pending, hasLength(4));
      pending[2].complete();
      pending[3].complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('live data and inherited text scale survive viewport reuse', (
    tester,
  ) async {
    final scaleSetting = ValueNotifier(1.0);
    final revision = ValueNotifier(0);
    final scales = <double>[];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ValueListenableBuilder<double>(
          valueListenable: scaleSetting,
          builder: (_, scale, child) => MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          child: Builder(
            builder: (context) {
              final scale = MediaQuery.textScalerOf(context).scale(15);
              return FeedWidthBuilder(
                builder: (_) {
                  scales.add(scale);
                  return ValueListenableBuilder<int>(
                    valueListenable: revision,
                    builder: (_, value, _) => Text('batch $value'),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
    expect(find.text('batch 0'), findsOneWidget);
    revision.value = 1;
    await tester.pump();
    expect(find.text('batch 1'), findsOneWidget);
    expect(scales, [15]);
    scaleSetting.value = 2;
    await tester.pump();
    expect(scales, [15, 30]);
    expect(find.text('batch 1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    scaleSetting.dispose();
    revision.dispose();
  });

  testWidgets(
    'hidden routes and backgrounding clear hints without cancelling the tap',
    (tester) async {
      final pending = <Completer<void>>[];
      Future<void> open() {
        final completion = Completer<void>();
        pending.add(completion);
        return completion.future;
      }

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(card(tap: open));
      await tester.tap(target);
      await tester.pump(const Duration(milliseconds: 301));
      final hint = find.byIcon(Icons.hourglass_top_rounded);
      expect(hint, findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(hint, findsNothing);
      await tester.tap(target);
      await tester.pumpWidget(card(tap: open, active: false));
      await tester.pump(const Duration(milliseconds: 310));
      await tester.pumpWidget(card(tap: open));
      expect(hint, findsNothing);
      expect(pending, hasLength(2));
      for (final request in pending) {
        expect(request.isCompleted, isFalse);
        request.complete();
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the overflow action does not press or open a video', (
    tester,
  ) async {
    var menuTaps = 0;
    const key = Key('menu');
    await tester.pumpWidget(
      card(
        tap: () async => fail('menu opened the card'),
        menu: Positioned(
          right: 0,
          bottom: 0,
          child: GestureDetector(
            onTap: () => menuTaps++,
            behavior: HitTestBehavior.opaque,
            child: const SizedBox.square(key: key, dimension: 32),
          ),
        ),
      ),
    );
    final pointer = await tester.startGesture(
      tester.getCenter(find.byKey(key)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(scale(tester), 1);
    await pointer.up();
    expect(menuTaps, 1);
  });
}
