import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:PiliPlus/utils/pixel_layout.dart';
import 'package:PiliPlus/common/widgets/progress_bar/audio_video_progress_bar.dart';

void main() {
  bool dock(double w, double h, {bool full=false, bool split=false, double? video}) =>
    usePortraitTransport(width:w,height:h,safeInsets:54,videoHeight:video ?? w*9/16,
        fullscreen:full,sideBySide:split);
  test('regular portrait VOD keeps the complete video surface', () {
    expect(dock(412, 915), isTrue);
    expect(dock(320, 640), isTrue);
  });
  test('fullscreen, short panes and landscape use in-picture controls', () {
    expect(dock(412, 915, full:true), isFalse);
    expect(dock(915, 412), isFalse);
    expect(dock(412, 915, split:true), isFalse);
    expect(dock(412, 915, video:700), isFalse);
    expect(dock(280, 550), isFalse);
  });
  testWidgets('waveform clamps the track at either end and preserves seek units', (tester) async {
    int? seek;
    for (final p in [0, 45, 90]) {
      await tester.pumpWidget(Directionality(textDirection:TextDirection.ltr,
        child:Center(child:SizedBox(width:300,child:ProgressBar(
          total:90,progress:p,buffered:80,minHeight:36,expressiveThumb:true,
          baseBarColor:const Color(0xffaaaaaa),progressBarColor:const Color(0xff111111),
          bufferedBarColor:const Color(0xff555555),thumbColor:const Color(0xff111111),
          thumbGlowColor:const Color(0x33111111),onDragStart:(_){},onSeek:(ms)=>seek=ms,
        )))));
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.byType(ProgressBar));
    await tester.pumpAndSettle();
    expect(seek, closeTo(45000, 1000));
  });
}
