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
