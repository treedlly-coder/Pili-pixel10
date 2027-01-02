import 'package:PiliPlus/utils/pixel_performance.dart';
import 'package:PiliPlus/utils/pixel_playback.dart';
import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:PiliPlus/utils/pixel_startup_report.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('PiliNara');
  final bus = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => bus.setMockMethodCallHandler(channel, null));

  test('V03 snapshots keep both routes distinct after manual recovery', () {
    final report = StartupRouteReport();
    final row = OpenReport(PlayEntry.manual, 0, true, true)
      ..triggerMs = 2001
      ..observed = 125;
    report.observe(row, 'V03 备用线路重试', 3000);
    expect(report.summary, isEmpty);
    row
      ..route = '备用线路'
      ..reopens = 1
      ..observed = null;
    report.observe(row, 'V03 起播无进展', 11095);
    expect(report.summary, contains('主线路触发恢复 2001 ms　位置 125 ms'));
    expect(report.summary, contains('切换请求至失败 8095 ms（含换源）'));
    expect(report.summary, contains('备用位置 无正值采样　缓冲增长 截至失败未观测'));
    expect(report.summary, contains('未确认推进'));
    row
      ..manualRetries = 1
      ..reopens = 2
      ..firstGrowthMs = 11900
      ..observed = 550
      ..advanced = true;
    expect(report.summary, contains('手动重试 1 次　已恢复推进'));
    expect(report.summary, contains('备用位置 无正值采样　缓冲增长 截至失败未观测'));
    expect(report.summary, isNot(contains('550')));
  });

  test('V03 does not join different opens or expose raw errors', () {
    final first = OpenReport(PlayEntry.manual, 0, true, true)..triggerMs = 2000;
    final other = OpenReport(PlayEntry.manual, 0, true, true)
      ..triggerMs = 2000
      ..route = '备用线路'
      ..reopens = 1;
    final report = StartupRouteReport()
      ..observe(first, 'V03 备用线路重试', 5000)
      ..observe(other, 'V03 起播无进展', 6000)
      ..observe(first, 'https://cdn.example/?private', 7000)
      ..observe(first, 'V03 起播无进展', 8000);
    expect(report.summary, isEmpty);
    first
      ..firstGrowthMs = 8000
      ..reopens = 1
      ..route = '备用线路';
    report.observe(first, 'V03 起播无进展', 16000);
    expect(report.summary, contains('切换请求后首次观测'));
    expect(report.summary, isNot(contains('private')));
  });

  test('a recovered first frame keeps the initial failed attempt', () {
    final attempts = AttemptBook();
    final attempt = attempts.add(0)..finish(PlayOutcome.failed);
    final trace = PixelPlayback(100, reused: false)
      ..attempt = attempt
      ..retries = 2
      ..frame(13000);
    final history = PlayHistory()..add(trace);
    attempt.finish(PlayOutcome.ready, 13000);
    expect(attempts.report, contains('就绪 0　失败 1'));
    expect(history.length, 1);
    expect(PixelRuntime.summary, contains('手动恢复保留原失败'));
  });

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
