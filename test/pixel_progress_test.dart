import 'package:PiliPlus/common/widgets/progress_bar/audio_video_progress_bar.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const color = Color(0xffffffff);
  Widget bar(List<int> seeks, VoidCallback cancel) => Center(
    child: SizedBox(
      width: 300,
      child: ProgressBar(
        progress: 20,
        total: 100,
        minHeight: 36,
        expressiveThumb: true,
        baseBarColor: color,
        progressBarColor: color,
        bufferedBarColor: color,
        thumbColor: color,
        thumbGlowColor: color,
        onSeek: seeks.add,
        onDragStart: (_) {},
        onDragCancel: cancel,
      ),
    ),
  );

  testWidgets('accessibility steps use the same milliseconds as touch', (tester) async {
    final seeks = <int>[];
    await tester.pumpWidget(bar(seeks, () {}));
    final target = find.byType(ProgressBar);
    expect(tester.getSize(target).height, 36);
    final render = tester.renderObject<RenderProgressBar>(target);
    render.increaseAction();
    render.decreaseAction();
    expect(seeks, [25000, 20000]);
    await tester.tap(target);
    await tester.pump();
    expect(seeks.last, 50000);
  });

  testWidgets('system cancellation restores progress and never commits a seek', (tester) async {
    final seeks = <int>[];
    var cancelled = 0;
    await tester.pumpWidget(bar(seeks, () => cancelled++));
    final target = find.byType(ProgressBar);
    final drag = await tester.startGesture(tester.getCenter(target));
    await drag.moveBy(const Offset(60, 0));
    await drag.cancel();
    await tester.pump();
    expect(cancelled, 1);
    expect(seeks, isEmpty);
    expect(tester.renderObject<RenderProgressBar>(target).progress, 20);
  });
}
