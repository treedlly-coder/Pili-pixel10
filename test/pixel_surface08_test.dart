import 'package:PiliPlus/common/widgets/pixel_frost.dart';
import 'package:PiliPlus/common/widgets/pixel_motion.dart';
import 'package:PiliPlus/common/widgets/sliver/sliver_floating_header.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget app(
  Widget child, {
  bool reduced = false,
  bool contrast = false,
  bool rtl = false,
}) => MaterialApp(
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(disableAnimations: reduced, highContrast: contrast),
      child: Directionality(
        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
        child: Material(child: Center(child: child)),
      ),
    ),
  ),
);

Widget nav(
  int selected, {
  bool rtl = false,
  bool reduced = false,
  ValueChanged<int>? onTap,
}) => app(
  SizedBox(
    width: 360,
    child: PixelNavigation(
      selected: selected,
      labels: const ['首页', '动态', '我的'],
      icon: (index, active) =>
          Icon([Icons.home, Icons.explore, Icons.person][index]),
      onSelect: onTap ?? (_) {},
    ),
  ),
  rtl: rtl,
  reduced: reduced,
);

final indicator = find.byWidgetPredicate(
  (widget) =>
      widget is DecoratedBox &&
      widget.decoration is ShapeDecoration &&
      (widget.decoration as ShapeDecoration).shape is StadiumBorder,
);

void main() {
  testWidgets('one stretch over two destinations, uninterrupted end position', (
    tester,
  ) async {
    await tester.pumpWidget(nav(0));
    await tester.pumpAndSettle();
    final origin = tester.getCenter(indicator).dx;
    await tester.pumpWidget(nav(2));
    double widest = 64;
    var contracting = false;
    for (var i = 0; i < 46; i++) {
      await tester.pump(const Duration(milliseconds: 5));
      final width = tester.getSize(indicator).width;
      if (width > widest) {
        expect(contracting, isFalse);
        widest = width;
      } else if (width < widest - .1) {
        contracting = true;
      }
      if (contracting && i > 11) expect(width, lessThan(78.9));
      if (i == 8) expect(width, greaterThan(78.5));
    }
    expect(widest, closeTo(79, .2));
    expect(tester.getCenter(indicator).dx - origin, closeTo(240, .01));
    expect(tester.getSize(indicator), const Size(64, 36));
  });

  testWidgets('retargeting starts at the in-flight center and width', (
    tester,
  ) async {
    await tester.pumpWidget(nav(0));
    await tester.pumpWidget(nav(2));
    await tester.pump(const Duration(milliseconds: 30));
    final before = tester.getRect(indicator);
    await tester.pumpWidget(nav(1));
    expect(tester.getRect(indicator), before);
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(indicator).dx,
      tester.getCenter(find.byType(PixelNavigation)).dx,
    );
  });

  testWidgets('reduced motion, logical order and full destination hit areas', (
    tester,
  ) async {
    int? tapped;
    await tester.pumpWidget(nav(0, rtl: true, reduced: true));
    final origin = tester.getCenter(indicator).dx;
    await tester.pumpWidget(
      nav(2, rtl: true, reduced: true, onTap: (n) => tapped = n),
    );
    expect(tester.getCenter(indicator).dx, origin - 240);
    expect(tester.getSize(indicator), const Size(64, 36));
    await tester.tapAt(
      tester.getTopLeft(find.byType(PixelNavigation)) + const Offset(127, 8),
    );
    expect(tapped, 1);
  });

  testWidgets(
    'static tile B, scheme brightness, high contrast and pure black',
    (tester) async {
      late BoxDecoration regular, dark, black;
      Widget sample() => Builder(
        builder: (context) {
          regular = PixelFrost.decoration(context);
          dark = PixelFrost.decoration(context, dark: true, strength: .8);
          return Theme(
            data: ThemeData.dark().copyWith(
              colorScheme: ThemeData.dark().colorScheme.copyWith(
                surface: Colors.black,
              ),
            ),
            child: Builder(
              builder: (context) {
                black = PixelFrost.decoration(context);
                return const PixelFrost(child: SizedBox(width: 80, height: 48));
              },
            ),
          );
        },
      );
      await tester.pumpWidget(app(sample()));
      expect(regular.image!.image, PixelFrost.grain);
      expect(regular.image!.opacity, .044);
      expect(dark.image!.opacity, closeTo(.034 * .8, .00001));
      expect(black.image, isNull);
      await tester.pumpWidget(app(sample(), contrast: true));
      expect(regular.image, isNull);
      expect(regular.gradient, isNull);
      expect(dark.image, isNull);
    },
  );

  testWidgets(
    'switch animation retains the same child, reduced mode stops displacement',
    (tester) async {
      final key = GlobalKey();
      final content = SizedBox(key: key, width: 160, height: 64);
      Widget page(int i, {bool reduce = false}) => app(
        PixelPageEntrance(selected: i, child: content),
        reduced: reduce,
      );
      await tester.pumpWidget(page(0));
      final old = key.currentContext;
      final origin = tester.getCenter(find.byKey(key));
      await tester.pumpWidget(page(2));
      expect(tester.getCenter(find.byKey(key)).dx, origin.dx + 8);
      await tester.pump(const Duration(milliseconds: 160));
      expect(tester.getCenter(find.byKey(key)), origin);
      await tester.pumpWidget(page(1, reduce: true));
      expect(tester.getCenter(find.byKey(key)), origin);
      expect(key.currentContext, same(old));
    },
  );

  testWidgets(
    'comment header floats with no layout change and disposes its painter',
    (tester) async {
      await tester.pumpWidget(
        app(
          const SizedBox(
            width: 340,
            height: 300,
            child: CustomScrollView(
              slivers: [
                SliverFloatingHeaderWidget(
                  backgroundColor: Colors.white,
                  floatingDecoration: BoxDecoration(color: Colors.blue),
                  child: SizedBox(height: 48, child: Text('最热评论')),
                ),
                SliverToBoxAdapter(child: SizedBox(height: 1500)),
              ],
            ),
          ),
        ),
      );
      final header = tester.renderObject<RenderSliverFloatingHeader>(
        find.byType(SliverFloatingHeaderWidget),
      );
      expect(header.geometry!.layoutExtent, 48);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -240));
      await tester.pumpAndSettle();
      // Keep the pointer down for layout. A whole drag between two frames
      // leaves the viewport idle before the floating header sees its direction.
      final drag = await tester.startGesture(
        tester.getCenter(find.byType(CustomScrollView)),
      );
      await drag.moveBy(const Offset(0, 32));
      await tester.pump();
      await drag.moveBy(const Offset(0, 80));
      await tester.pump();
      expect(header.geometry!.paintExtent, 48);
      await drag.up();
      await tester.pumpAndSettle();
      expect(header.geometry!.layoutExtent, 0);
      expect(header.geometry!.paintExtent, 48);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );
}
