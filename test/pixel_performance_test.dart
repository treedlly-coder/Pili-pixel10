import 'package:PiliPlus/utils/pixel_performance.dart';
import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('PiliNara');
  final bus = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => bus.setMockMethodCallHandler(channel, null));

  test('native report passes a small complete snapshot and the live theme', () async {
    final palette = ColorScheme.fromSeed(seedColor: const Color(0xff455478), brightness: Brightness.dark);
    final sent = <MethodCall>[];
    bus.setMockMethodCallHandler(channel, (call) async {
      sent.add(call);
      return true;
    });
    expect(await PixelPerformance.open(palette), isTrue);
    expect(sent.single.method, 'pixelPerformance');
    final raw = sent.single.arguments as Map;
    expect(raw.keys, unorderedEquals(['version', 'dark', 'colors', 'sections']));
    expect(raw['dark'], isTrue);
    expect((raw['colors'] as Map)['primary'], palette.primary.toARGB32());
    final sections = (raw['sections'] as List).cast<String>();
    expect(sections.length, 5);
    for (final (i, label) in ['设备状态', '刷新率', '推荐滚动', '首屏缓存', '播放阶段'].indexed) {
      expect(sections[i], contains(label));
    }
    expect([raw['version'], ...sections].join('\n'), PixelRuntime.summary);
  });

  test('unavailable or rejecting native page allows inline fallback', () async {
    final palette = ColorScheme.fromSeed(seedColor: const Color(0xff41588c));
    expect(await PixelPerformance.open(palette), isFalse);
    bus.setMockMethodCallHandler(channel, (call) async => false);
    expect(await PixelPerformance.open(palette), isFalse);
  });
}
