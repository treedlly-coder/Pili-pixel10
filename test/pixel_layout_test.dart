import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:PiliPlus/utils/pixel_layout.dart';
import 'package:PiliPlus/common/widgets/progress_bar/audio_video_progress_bar.dart';

void main() {
  for (final factor in [1.0, 1.3, 1.5, 2.0]) {
    test('reserve two title lines, stats, author and controls at $factor', () {
      final scaler = TextScaler.linear(factor);
      final h = pixelCardTextHeight(scaler.scale);
      expect(h, greaterThanOrEqualTo(12 + (15 * 2.72 + 14 * 1.35 + 12 * 1.5) * factor));
      expect(pixelCardWidth(210, scaler.scale(15)), factor >= 1.5 ? double.infinity : 210);
      expect(pixelTimeHeight(scaler.scale(13)), greaterThanOrEqualTo(13 * factor * 1.4 + 10));
    });
  }

  test('do not estimate small type by scaling the full row height', () {
    double nonlinear(double size) => size < 14 ? size * 2 : size * 1.5;
    expect(pixelCardTextHeight(nonlinear), 142);
    expect(usePortraitTransport(fullscreen: false, sideBySide: false,
      width: 360, height: 560, safeInsets: 56, videoHeight: 240, extraHeight: 12), isFalse);
  });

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
