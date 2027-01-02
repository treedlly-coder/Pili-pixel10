import 'package:PiliPlus/common/widgets/flutter/popup_menu.dart';
import 'package:PiliPlus/common/widgets/pixel_frost.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/app_bar_ani.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/backward_seek.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/forward_seek.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/player_motion.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/speed_lock_arrows.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child, {bool reduced = false}) => MaterialApp(
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
      child: Material(child: Center(child: child)),
    ),
  ),
);

double _hintOpacity(WidgetTester tester) => tester
    .widget<Opacity>(
      find.descendant(
        of: find.byType(SeekHintFade),
        matching: find.byType(Opacity),
      ),
    )
    .opacity;

void main() {
  for (final forward in [true, false]) {
    testWidgets('seek $forward fades by 100 ms but submits at 400 ms', (
      tester,
    ) async {
      final seen = <Duration>[];
      const step = Duration(seconds: 10);
      await tester.pumpWidget(
        _app(
          SeekHintFade(
            child: forward
                ? ForwardSeekIndicator(duration: step, onSubmitted: seen.add)
                : BackwardSeekIndicator(duration: step, onSubmitted: seen.add),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(_hintOpacity(tester), closeTo(.5, .01));
      await tester.pump(const Duration(milliseconds: 50));
      expect(_hintOpacity(tester), 1);
      await tester.pump(const Duration(milliseconds: 299));
      expect(seen, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      expect(seen, [step]);
    });
  }

  testWidgets('reduced motion preserves the in-flight seek tap accumulator', (
    tester,
  ) async {
    final seen = <Duration>[];
    final hint = SeekHintFade(
      child: ForwardSeekIndicator(
        duration: const Duration(seconds: 10),
        onSubmitted: seen.add,
      ),
    );
    await tester.pumpWidget(_app(hint));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('快进10秒'));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pumpWidget(_app(hint, reduced: true));
    expect(_hintOpacity(tester), 1);
    expect(find.text('快进20秒'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 389));
    expect(seen, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    expect(seen, [const Duration(seconds: 20)]);
  });

  testWidgets(
    'gesture feedback uses a single dark surface and static arrows when reduced',
    (tester) async {
      const hint = PlayerHint(visible: true, child: SpeedLockArrows());
      await tester.pumpWidget(_app(hint));
      expect(find.byIcon(Icons.keyboard_arrow_up_rounded), findsNWidgets(2));
      await tester.pumpWidget(_app(hint, reduced: true));
      await tester.pumpAndSettle();
      final surface = tester.widget<PixelFrost>(find.byType(PixelFrost));
      expect(surface.dark, isTrue);
      expect(surface.strength, .8);
      expect(
        find.byIcon(Icons.keyboard_double_arrow_up_rounded),
        findsOneWidget,
      );
      expect(find.byType(BackdropFilter), findsNothing);
      await tester.pumpWidget(_app(hint));
      expect(find.byIcon(Icons.keyboard_arrow_up_rounded), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('top and bottom bars settle together without overshoot', (
    tester,
  ) async {
    final controller = AnimationController(vsync: tester, value: .5);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            for (final top in [true, false])
              AppBarAni(
                controller: controller,
                isTop: top,
                isFullScreen: true,
                removeSafeArea: true,
                child: const SizedBox(height: 40),
              ),
          ],
        ),
      ),
    );
    final bars = tester
        .widgetList<SlideTransition>(
          find.descendant(
            of: find.byType(AppBarAni),
            matching: find.byType(SlideTransition),
          ),
        )
        .toList();
    expect(bars.first.position.value.dy, inExclusiveRange(-.5, 0));
    expect(
      bars.last.position.value.dy,
      closeTo(-1.2 * bars.first.position.value.dy, .001),
    );
    controller.value = 1;
    for (final bar in bars) {
      expect(bar.position.value, Offset.zero);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'one menu backdrop preserves selection, scrolling, dismissal and replay',
    (tester) async {
      final tapped = <int>[];
      final selected = <int>[];
      var canceled = 0;
      await tester.pumpWidget(
        _app(
          StaticPopupMenuButton<int>(
            frosted: true,
            initialValue: 15,
            requestFocus: false,
            onSelected: selected.add,
            onCanceled: () {
              canceled++;
            },
            itemBuilder: (_) => [
              for (var i = 0; i < 18; i++)
                PopupMenuItem<int>(
                  value: i,
                  onTap: () => tapped.add(i),
                  child: Text('option $i'),
                ),
            ],
            child: const Text('open'),
          ),
          reduced: true,
        ),
      );
      for (var turn = 0; turn < 2; turn++) {
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        final entries = tester.widgetList<CustomPopupMenuItem<int>>(
          find.byType(CustomPopupMenuItem<int>, skipOffstage: false),
        );
        expect(
          entries.where((item) => item.menuBackdrop != null),
          hasLength(1),
        );
        expect(entries.singleWhere((item) => item.selected).value, 15);
        expect(find.text('option 15').hitTestable(), findsOneWidget);
        expect(find.text('option 0').hitTestable(), findsNothing);

        // material_ui exposes its registered ink features only in debug mode
        // and only on the concrete render object, not MaterialInkController.
        final first = find
            .byType(CustomPopupMenuItem<int>, skipOffstage: false)
            .first;
        final context = tester.element(first);
        final dynamic menu = Material.of(context);
        final features = menu.debugInkFeatures as List<InkFeature>;
        final ink = features.whereType<InkDecoration>().single;
        expect(ink.referenceBox, same(menu));
        expect(
          ink.referenceBox.size.height,
          greaterThan(tester.getSize(first).height),
        );
        expect(
          (ModalRoute.of(context)! as PopupRoute).transitionDuration,
          Duration.zero,
        );
        expect(find.byType(BackdropFilter), findsNothing);
        if (turn == 0) {
          await tester.ensureVisible(find.text('option 1'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('option 1'));
        } else {
          await tester.tapAt(const Offset(1, 1));
        }
        await tester.pumpAndSettle();
        expect(find.text('option 1'), findsNothing);
        expect(features.whereType<InkDecoration>(), isEmpty);
      }
      expect(tapped, [1]);
      expect(selected, [1]);
      expect(canceled, 1);
    },
  );

  testWidgets('volume slider keeps the popup open while dragging', (
    tester,
  ) async {
    final values = <double>[];
    await tester.pumpWidget(
      _app(
        StaticPopupMenuButton<int>(
          frosted: true,
          requestFocus: false,
          itemBuilder: (_) => [
            PopupMenuItem<int>(
              enabled: false,
              padding: EdgeInsets.zero,
              child: Slider(value: .3, onChanged: values.add),
            ),
          ],
          child: const Text('volume'),
        ),
      ),
    );
    await tester.tap(find.text('volume'));
    await tester.pumpAndSettle();
    final slider = find.byType(Slider);
    await tester.drag(slider, const Offset(20, 0));
    await tester.pumpAndSettle();
    expect(values, isNotEmpty);
    expect(slider, findsOneWidget);
    await tester.tapAt(const Offset(1, 1));
    await tester.pumpAndSettle();
    expect(slider, findsNothing);
  });
}
