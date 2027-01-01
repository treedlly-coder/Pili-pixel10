import 'package:PiliPlus/utils/pixel_covers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _FlingPhysics extends ScrollPhysics {
  const _FlingPhysics({super.parent});

  @override
  _FlingPhysics applyTo(ScrollPhysics? ancestor) =>
      _FlingPhysics(parent: buildParent(ancestor));

  @override
  bool recommendDeferredLoading(
    double velocity, ScrollMetrics metrics, BuildContext context,
  ) => true;
}

void main() {
  Widget grid(CoverWindow window, ScrollController controller, Set<int> shown) =>
      Directionality(textDirection: TextDirection.ltr, child: Align(
        alignment: Alignment.topLeft, child: SizedBox(
          width: 200, height: 200,
          child: CoverScope(window: window, child: GridView.builder(
            controller: controller,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2),
            itemCount: 8,
            itemBuilder: (_, index) => PixelCover(
              key: ValueKey(index),
              cached: () => false,
              childBuilder: (_) { shown.add(index); return const SizedBox(); },
              placeholder: (_) => const SizedBox(),
            ),
          )),
        ),
      ));

  testWidgets('G5 fast ticks admit one visible miss every other frame and stop drains the rest', (t) async {
    final window = CoverWindow()..stride = 100;
    final scroll = ScrollController();
    final shown = <int>{};
    await t.pumpWidget(grid(window, scroll, shown));
    expect(shown, {0, 1, 2, 3});
    window.start();
    window.motion.update(200, 20);
    scroll.jumpTo(200);
    for (var i = 0; i < 4; i++) {
      window.wake();
      await t.pump();
    }
    await t.pump();
    expect(shown.length, 6);
    window.stop();
    await t.pump();
    await t.pump();
    expect(shown, {0, 1, 2, 3, 4, 5, 6, 7});
    await t.pumpWidget(const SizedBox());
    window.dispose();
    scroll.dispose();
  });

  testWidgets('G5 staggers adjacent prefetches and cancels unstarted work on reversal', (t) async {
    final window = CoverWindow()..stride = 100;
    final scroll = ScrollController();
    final shown = <int>{};
    await t.pumpWidget(grid(window, scroll, shown));
    window.start();
    window.motion.update(1, 1);
    window.wake();
    await t.pump();
    window.motion.update(-1, 1);
    await t.pump();
    await t.pump();
    expect(shown, {0, 1, 2, 3, 4});
    window.motion.update(1, 1);
    window.wake();
    await t.pump();
    await t.pump();
    expect(shown, {0, 1, 2, 3, 4, 5});
    window.wake();
    await t.pumpWidget(const SizedBox());
    window.dispose();
    scroll.dispose();
    await t.pump();
    expect(t.takeException(), isNull);
  });

  testWidgets('G5 pressure blocks lookahead but keeps both visible slots', (t) async {
    final window = CoverWindow()..stride = 100;
    final scroll = ScrollController();
    final shown = <int>{};
    await t.pumpWidget(grid(window, scroll, shown));
    window.start();
    window.motion.update(1, 1);
    window.pressure();
    window.wake();
    await t.pump();
    await t.pump();
    expect(shown.length, 4);
    scroll.jumpTo(200);
    window.wake();
    await t.pump();
    await t.pump();
    expect(shown.length, 6);
    await t.pump();
    expect(shown.length, 8);
    await t.pumpWidget(const SizedBox());
    window.dispose();
    scroll.dispose();
  });

  testWidgets('viewport expansion releases a parked tile without scrolling or explicit wake', (tester) async {
    final window = CoverWindow();
    final height = ValueNotifier<double>(400);
    final mounted = <int>{}, loaded = <int>{};
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Align(alignment: Alignment.topLeft, child: ValueListenableBuilder<double>(
        valueListenable: height,
        builder: (_, h, child) => SizedBox(height: h, width: 200, child: child),
        child: CoverViewport(window: window, child: ListView.builder(
          itemCount: 6, itemExtent: 100,
          itemBuilder: (_, index) {
            mounted.add(index);
            return PixelCover(
              key: ValueKey(index), cached: () => false,
              placeholder: (_) => const SizedBox(),
              childBuilder: (_) { loaded.add(index); return const SizedBox(); },
            );
          },
        )),
      )),
    ));
    await tester.pump();
    expect(mounted, contains(4));
    expect(loaded, isNot(contains(4)));
    height.value = 500;
    for (int i = 0; i < 4; i++) { await tester.pump(); }
    expect(loaded, contains(4));
    await tester.pumpWidget(const SizedBox());
    window.dispose();
    height.dispose();
  });

  testWidgets('late profile activation attaches an existing cover and retains return recovery', (tester) async {
    final window = CoverWindow();
    bool ready = true;
    final before = CoverWindow.restored;
    final tile = PixelCover(
      paced: false, cached: () => ready,
      placeholder: (_) => const SizedBox(),
      childBuilder: (_) => const SizedBox(),
    );
    await tester.pumpWidget(CoverViewport(window: window, profile: false, child: tile));
    await tester.pumpWidget(CoverViewport(window: window, profile: true, child: tile));
    await tester.pump();
    window.visibility(false);
    window.pressure();
    ready = false;
    window.visibility(true);
    await tester.pump();
    await tester.pump();
    expect(CoverWindow.restored, before + 1);
    await tester.pumpWidget(const SizedBox());
    window.dispose();
  });

  testWidgets('a cold first row delays idle lookahead for at most 375 ms', (tester) async {
    final window = CoverWindow()..stride = 100;
    final scroll = ScrollController();
    final shown = <int>{};
    await tester.pumpWidget(grid(window, scroll, shown));
    window.motion.update(1, 1);
    window.wake();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 374));
    await tester.pump();
    expect(shown, {0, 1, 2, 3});
    // No scrolling, cache hit or explicit wake is needed at the deadline.
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(shown, {0, 1, 2, 3, 4, 5});
    await tester.pumpWidget(const SizedBox());
    window.dispose();
    scroll.dispose();
  });

  testWidgets('offscreen misses park, reverse and only resume in the active direction', (tester) async {
    final window = CoverWindow()..stride = 100;
    final loaded = <int>{};
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Align(alignment: Alignment.topLeft, child: SizedBox(
        height: 400, width: 200,
        child: CoverScope(window: window, child: ListView.builder(
          itemCount: 8, itemExtent: 100,
          itemBuilder: (_, index) => PixelCover(
            cached: () => false,
            placeholder: (_) => const SizedBox(),
            childBuilder: (_) {
              loaded.add(index);
              return const SizedBox();
            },
          ),
        )),
      )),
    ));
    await tester.pump();
    expect(loaded, {0, 1, 2, 3});
    window.motion.update(-1, 1);
    window.wake();
    await tester.pump();
    await tester.pump();
    expect(loaded, {0, 1, 2, 3});
    window.motion.update(1, 1);
    window.wake();
    await tester.pump();
    await tester.pump();
    expect(loaded, {0, 1, 2, 3, 4});
    window.stop();
    window.visibility(false);
    await tester.pumpWidget(const SizedBox());
    window.dispose();
  });

  testWidgets('return only restores previously decoded and now evicted covers', (tester) async {
    final window = CoverWindow();
    bool ready = true;
    int builds = 0;
    await tester.pumpWidget(CoverScope(window: window, child: PixelCover(
      cached: () => ready,
      placeholder: (_) => const SizedBox(),
      childBuilder: (_) {
        builds++;
        return const SizedBox();
      },
    )));
    final first = builds;
    window.visibility(false);
    window.visibility(true);
    await tester.pump();
    await tester.pump();
    expect(builds, first);
    window.visibility(false);
    ready = false;
    window.visibility(true);
    await tester.pump();
    await tester.pump();
    expect(builds, first + 1);
    await tester.pumpWidget(const SizedBox());
    window.dispose();
  });

  test('direction changes retire work behind the viewport', () {
    final motion = CoverMotion()..update(5, 1);
    expect(motion.ahead(600, 100, 600, 180), isTrue);
    expect(motion.ahead(780, 100, 600, 180), isFalse);
    motion.update(-3, 2);
    expect(motion.ahead(600, 100, 600, 180), isFalse);
    expect(motion.ahead(-110, 100, 600, 180), isTrue);
    expect(motion.ahead(-280, 100, 600, 180), isFalse);
  });

  test('fling hysteresis suspends speculative decodes until slow drag', () {
    final motion = CoverMotion()..update(5, 8);
    expect(motion.fast, isTrue);
    motion.update(2, 4);
    expect(motion.ahead(610, 100, 600, 180), isFalse);
    motion.update(1, 2);
    expect(motion.ahead(610, 100, 600, 180), isTrue);
  });

  test('identical primary and fallback consult the cache only once', () {
    var calls = 0;
    final index = CoverKeyIndex()..record('a', 240, 1);
    expect(index.cached('a', 'a', 240, (_) {calls++; return false;}), isNull);
    expect(calls, 1);
  });

  test('only a decoded cover bypasses the queue and a fallback hit is retained', () {
    final index = CoverKeyIndex(limit: 2)..record('small', 320, 1);
    expect(index.cached('small', 'original', 320, (_) => false), isNull);
    index
      ..forget('small', 320)
      ..record('original', 320, 2)
      ..record('cold', 320, 3);
    expect(index.cached('small', 'original', 320, (key) => key == 2), 'original');
    index.record('next', 320, 4);
    expect(index.cached('small', 'original', 320, (_) => true), 'original');
    expect(index.cached('small', 'original', 240, (_) => true), isNull);
    expect(index.cached('cold', 'cold', 320, (_) => true), isNull);
    index.forget('original', 320);
    expect(index.cached('small', 'original', 320, (_) => true), isNull);
  });

  testWidgets('a slow drag queues a newly visible miss for one frame', (tester) async {
    final scroll = ScrollController();
    final show = ValueNotifier(false);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: ListView(
        controller: scroll,
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: show,
            builder: (_, visible, _) => visible
                ? PixelCover(
                    placeholder: (_) => const SizedBox(key: Key('waiting'), height: 100),
                    childBuilder: (_) => const SizedBox(key: Key('loaded'), height: 100),
                  )
                : const SizedBox(height: 100),
          ),
          const SizedBox(height: 2000),
        ],
      ),
    ));
    final gesture = await tester.startGesture(const Offset(200, 250));
    await gesture.moveBy(const Offset(0, -25));
    await tester.pump(const Duration(milliseconds: 100));
    expect(scroll.position.isScrollingNotifier.value, isTrue);
    show.value = true;
    await tester.pump();
    expect(find.byKey(const Key('waiting')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('loaded')), findsOneWidget);
    await gesture.up();
    await tester.pumpWidget(const SizedBox());
    scroll.dispose();
    show.dispose();
  });

  testWidgets('rapid scroll builds only surviving image children', (tester) async {
    var built = 0;
    Widget feed() => Directionality(
      textDirection: TextDirection.ltr,
      child: ListView(
        physics: const _FlingPhysics(),
        children: [
          PixelCover(
            placeholder: (_) => const SizedBox(height: 100),
            childBuilder: (_) {
              built++;
              return const SizedBox(height: 100);
            },
          ),
        ],
      ),
    );
    await tester.pumpWidget(feed());
    expect(built, 0);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(built, 0);
    await tester.pumpWidget(feed());
    await tester.pumpAndSettle();
    expect(built, 1);
  });

  testWidgets('initial visible covers do not wait for a frame', (tester) async {
    await tester.pumpWidget(PixelCover(
      placeholder: (_) => const SizedBox(key: Key('placeholder')),
      childBuilder: (_) => const SizedBox(key: Key('cover')),
    ));
    expect(find.byKey(const Key('cover')), findsOneWidget);
  });

  testWidgets('fling defers transient covers and cancels disposed tiles', (tester) async {
    final queue = CoverQueue();
    final ready = <int>[];
    var fast = true;
    void dropped() => ready.add(-1);
    queue.add(dropped, () => fast);
    for (var i = 0; i < 5; i++) {
      queue.add(() => ready.add(i), () => fast);
    }
    await tester.pump();
    queue.remove(dropped);
    await tester.pump();
    await tester.pump();
    expect(ready, isEmpty);
    await tester.pump();
    expect(ready, [0]);
    fast = false;
    await tester.pump();
    expect(ready, [0, 1, 2]);
    await tester.pump();
    expect(ready, [0, 1, 2, 3, 4]);
  });

  testWidgets('cancelling the last tile stops queue work', (tester) async {
    final queue = CoverQueue();
    void tile() => fail('disposed tile was started');
    queue.add(tile, () => true);
    queue.remove(tile);
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('visible covers take priority when a fling stops', (tester) async {
    final queue = CoverQueue();
    final ready = <int>[];
    for (var i = 0; i < 4; i++) {
      queue.add(() => ready.add(i), () => false, visible: () => i >= 2);
    }
    await tester.pump();
    expect(ready, [2, 3]);
    await tester.pump();
    expect(ready, [2, 3, 0, 1]);
  });

  testWidgets('warm cover bypasses fling placeholder', (tester) async {
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: ListView(
        physics: const _FlingPhysics(),
        children: [
          PixelCover(
            cached: () => true,
            childBuilder: (_) => const SizedBox(key: Key('hit'), height: 40),
            placeholder: (_) => const SizedBox(height: 40),
          ),
        ],
      ),
    ));
    expect(find.byKey(const Key('hit')), findsOneWidget);
  });

  testWidgets('two tiles arriving at different times age independently', (tester) async {
    final queue = CoverQueue();
    final ready = <int>[];
    queue.add(() => ready.add(1), () => true);
    for (var i = 0; i < 3; i++) {
      await tester.pump();
    }
    queue.add(() => ready.add(2), () => true);
    await tester.pump();
    await tester.pump();
    expect(ready, [1]);
    await tester.pumpAndSettle();
    expect(ready, [1, 2]);
  });

  testWidgets('a sustained fling spaces out uncached admissions', (tester) async {
    final queue = CoverQueue();
    final ready = <int>[];
    for (var i = 0; i < 3; i++) {
      queue.add(() => ready.add(i), () => true);
    }
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(ready, [0]);
    await tester.pump();
    expect(ready, [0, 1]);
    await tester.pumpAndSettle();
    expect(ready, [0, 1, 2]);
  });
}
