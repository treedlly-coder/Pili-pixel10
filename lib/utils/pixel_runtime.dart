import 'dart:async';
import 'dart:io';
import 'dart:ui' show FlutterView, FramePhase, FrameTiming;

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/utils/pixel_display.dart';
import 'package:PiliPlus/utils/pixel_playback.dart';
import 'package:PiliPlus/utils/pixel_policy.dart';
import 'package:PiliPlus/utils/pixel_covers.dart';
import 'package:PiliPlus/utils/pixel_startup_report.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

abstract final class PixelRuntime {
  static bool get enabled => BuildConfig.isPixel10 && Platform.isAndroid;
  static const _channel = MethodChannel('PiliNara');
  static Future<void> send(String method, [Object? value]) async {
    if (!enabled) return;
    try {
      await _channel.invokeMethod<void>(method, value);
    } on PlatformException {
      // Activity may be detaching during rotation or shutdown.
    } on MissingPluginException {
      // No host on a headless engine.
    }
  }

  static int _rate = 0;
  static void cadence([double fps = 0, double speed = 1]) {
    if (!enabled) return;
    final next = PixelPolicy.rate(fps, speed);
    if (next == _rate) return;
    _rate = next;
    unawaited(send('pixelRate', next));
  }

  static Set<String> supported = const <String>{};
  static Future<void>? _probe;
  static Future<void> warmCodecs() => _probe ??= _queryCodecs();
  static Future<void> _queryCodecs() async {
    if (!enabled) return;
    try {
      final formats = await _channel
          .invokeListMethod<String>('pixelDecoders')
          .timeout(const Duration(seconds: 3));
      supported = formats?.toSet() ?? const <String>{};
    } on Exception {
      // Keep the existing MediaCodec/auto-safe fallback.
    }
  }

  static final g5Profile = ValueNotifier(false);
  static bool get g5 => g5Profile.value;
  static Future<void> _detectProfile() async {
    try {
      g5Profile.value = await _channel.invokeMethod<bool>('pixelG5')
          .timeout(const Duration(seconds: 1)) ?? false;
    } on Exception {
      g5Profile.value = false;
    }
  }

  static final scrollSample = ScrollSample();
  static bool _listening = false;
  static Timer? _detach;
  static void _frames(List<FrameTiming> batch) {
    for (final frame in batch) {
      scrollSample.frame(
        frame.timestampInMicroseconds(FramePhase.vsyncStart),
        frame.buildDuration.inMicroseconds,
        frame.rasterDuration.inMicroseconds,
      );
    }
  }

  static bool _sampleQueued = false;
  static bool _scrolling = false;

  // Scroll notifications may run between frames. Read both the display rate
  // and timestamp together at the end of the frame that consumed the input.
  static void scrollFrame(FlutterView view) {
    if (!_scrolling || _sampleQueued) return;
    _sampleQueued = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _sampleQueued = false;
      if (!_scrolling) return;
      final now = binding.currentSystemFrameTimeStamp.inMicroseconds;
      scrollSample.observe(now, view.display.refreshRate);
    });
  }

  static void scroll(bool active, [FlutterView? view]) {
    if (!enabled) return;
    final binding = WidgetsBinding.instance;
    _scrolling = active;
    unawaited(send('pixelScroll', active));
    _detach?.cancel();
    if (active) {
      if (!_listening) binding.addTimingsCallback(_frames);
      _listening = true;
      if (view != null) scrollFrame(view);
      binding.ensureVisualUpdate();
    } else if (_listening) {
      binding.addPostFrameCallback((_) {
        if (!_scrolling) {
          scrollSample.stop(binding.currentSystemFrameTimeStamp.inMicroseconds);
        }
      });
      binding.ensureVisualUpdate();
      _detach = Timer(const Duration(milliseconds: 1500), () {
        binding.removeTimingsCallback(_frames);
        _listening = false;
      });
    }
  }

  static const benchmark = bool.fromEnvironment('pili.benchmark');
  static final benchmarkReady = ValueNotifier(false);
  static final attempts = AttemptBook();
  static Future<int?> predictionLink() async {
    if (!enabled || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return null;
    try {
      return await _channel.invokeMethod<int>('pixelPredictionLink')
          .timeout(const Duration(milliseconds: 180));
    } catch (_) {
      return null;
    }
  }

  static int planned = 0, hits = 0, discarded = 0;
  static PlayAttempt beginAttempt({bool switching = false, int? at}) {
    final row = attempts.add(at ?? elapsed, switching: switching)..arm();
    unawaited(_samplePower(row));
    return row;
  }

  static String _thermal(Object? level) {
    const levels = ['正常', '轻度', '中度', '严重', '危急', '紧急', '关机'];
    return level is int && level >= 0 && level < levels.length ? levels[level] : '—';
  }

  static Future<void> _samplePower(PlayAttempt row) async {
    try {
      final values = await _channel.invokeMapMethod<String, dynamic>('pixelConditions')
          .timeout(const Duration(milliseconds: 500));
      if (values != null) {
        row.power = '温控 ${_thermal(values['thermal'])} 省电 ${values['saving'] == true ? '开' : '关'}';
      }
    } catch (_) {}
  }

  // In memory only. Never store exception strings, media URLs or identifiers.
  static String playbackStep = '—', _playbackIssue = '—';
  static final _routes = StartupRouteReport();
  static String get playbackIssue => _playbackIssue;
  static set playbackIssue(String value) {
    _playbackIssue = value;
    _routes.observe(lastOpen, value, elapsed);
  }
  static OpenReport? lastOpen;
  static int progressTimeouts = 0;
  static void startCheck(String step) {
    lastOpen = null;
    playbackStep = step;
    playbackIssue = '—';
  }

  static final history = PlayHistory();
  static PixelPlayback? firstPlay, latestPlay;
  static String conditions = '设备状态　—';

  static DisplaySnapshot? _display;

  // A single native read for this card. Playback still samples only power.
  static Future<void> inspect() async {
    if (!enabled) return;
    String network = '未知', power = '—', thermal = '—';
    String nativePages = '';
    DisplaySnapshot? display;
    try {
      final data = await _channel.invokeMapMethod<String, dynamic>('pixelInspect')
          .timeout(const Duration(milliseconds: 800));
      thermal = _thermal(data?['thermal']);
      if (data?['saving'] is bool) power = data!['saving'] == true ? '开' : '关';
      network = data?['network'] as String? ?? '未知';
      if (data?['nativePages'] case final String text when text.isNotEmpty) {
        nativePages = '\n$text';
      }
      final raw = data?['display'];
      if (raw is Map) display = DisplaySnapshot(raw.cast<String, dynamic>());
    } catch (_) {
      // Local counters and copying remain available if the host detached.
    }
    final images = PaintingBinding.instance.imageCache.currentSizeBytes;
    final rss = ProcessInfo.currentRss;
    _display = display;
    conditions = '查看时 $network　温控 $thermal　省电 $power\n'
        '内存 RSS ${(rss / 1048576).round()} MiB　图片缓存 ${(images / 1048576).toStringAsFixed(1)} MiB$nativePages';
  }

  static void record(PixelPlayback trace) {
    if (trace.frameMs != null) firstPlay ??= trace;
    trace.attempt?.finish(PlayOutcome.ready, elapsed);
    if (benchmark) benchmarkReady.value = true;
    latestPlay = trace;
    history.add(trace);
  }
  static String decoder = '—';
  static int? voDrops, decoderDrops;
  static final _start = Stopwatch();
  static final _secondary = Completer<void>();
  static String cacheRead = '未读取', cacheWrite = '—';
  static int feedRequests = 0, feedRetries = 0;
  static int? firstTryMs;
  static int? requestMs, networkMs, parseMs, cachedMs, visibleMs;
  static int get elapsed => _start.elapsedMilliseconds;
  static String get compact {
    final t = latestPlay;
    final scroll = scrollSample;
    final over = scroll.frames < 60 ? '样本不足（${scroll.frames} 帧）'
        : '${scroll.slow}/${scroll.frames} 帧';
    final ms = t == null ? null : t.reused ? t.restartMs : t.frameMs;
    final timing = ms == null ? '—' : '$ms ms';
    return '新列表 ${visibleMs == null ? '—' : '$visibleMs ms'}　滚动超预算 $over\n'
        '${t?.entry.label ?? '点播'} · ${t?.reused == true ? '复用就绪' : '新建首帧'} $timing\n'
        '${t?.dimensions ?? '—'}　${t?.bufferPolicy ?? '—'}\n'
        '前 10 秒采样　${t?.cacheSummary ?? '—'}';
  }

  static const version = 'PiliPixel ${BuildConfig.versionName} · ${BuildConfig.versionCode}';

  static String get summary => [version, ...sections].join('\n');

  // The native detail page and plain text export have one source of truth.
  static List<String> get sections {
    final display = _display;
    final caps = supported.isEmpty ? '自动' : supported.join(' / ');
    return [
      conditions,
      display?.report ?? '刷新率　读取不可用',
      '${display?.scrollReport ?? '推荐滚动　暂无采样'}\n'
          '滚动配置　${g5 ? 'Pixel 10 · G5' : '通用'}　最近至多 ${ScrollSample.capacity} 帧\n'
          '${scrollSample.report}\n'
          '停滑 300 ms 未命中 ${CoverWindow.missing}/${CoverWindow.sampled}　返回重载 ${CoverWindow.restored}',
      '请求发出 ${_time(requestMs)}　缓存显示 ${_time(cachedMs)}\n'
          '首屏缓存 $cacheRead　最近写入 $cacheWrite\n'
          '首次尝试 ${_time(firstTryMs)}　首批请求 $feedRequests　命中批次重试 $feedRetries\n'
          '网络及解析 ${_time(networkMs)}　卡片处理 ${_time(parseMs)}\n'
          '新列表显示 ${_time(visibleMs)}\n首四张缓存命中采样 ms　${CoverWindow.firstFour}',
      '播放阶段 $playbackStep　最近异常 $playbackIssue\n'
          '${lastOpen?.summary ?? '本次打开 —'}\n本次运行进度超时 $progressTimeouts 次\n'
          '1080p60 硬解能力　$caps\n$_playbackDetails',
    ];
  }

  static String _time(int? ms) => ms == null ? '—' : '$ms ms';

  static String get _playbackDetails {
    final recent = latestPlay;
    final bits = recent?.bits;
    final bitrate = bits == null || bits <= 0 ? '—' : '${(bits / 1000000).toStringAsFixed(2)} Mbps';
    final warm = recent == null || recent.reused ? '—'
        : recent.warmStatus == '未预热' && recent.entry != PlayEntry.automatic
            ? '此入口未触发' : recent.warmStatus;
    final target = recent?.reused == true ? '复用就绪' : '首帧';
    final total = recent?.tapAt != null
        ? '点击播放到$target ${_time(recent?.tapToReadyMs)}'
        : recent?.requestStart != null
            ? '请求到$target ${_time(recent?.requestToReadyMs)}' : '本次未重新查询地址';
    final bytes = recent?.forwardBytes;
    final capacity = bytes == null ? '—' : '${(bytes / VodBuffer.mib).toStringAsFixed(1)} MiB';
    final mode = recent == null ? '—' : recent.reused
        ? '复用输出' : recent.warmed ? '命中预热' : '按需创建';
    return '${attempts.report}\n${_routes.summary}'
      '起播按首次结论计数，手动恢复保留原失败。就绪耗时包含重试成功样本。\n'
      '下一集地址 请求 $planned　命中 $hits　未使用 $discarded\n'
      '最近就绪播放入口 ${recent?.entry.label ?? '—'}　重试 ${recent?.retries ?? 0} 次\n'
      '视频 ${recent?.dimensions ?? '—'}　音频 ${recent?.audioCodec ?? '—'}\n'
      '标称码率 $bitrate　起播倍速 ${recent?.speed ?? '—'}×\n'
      '首次新播放器首帧 ${_time(firstPlay?.frameMs)}　最近点播地址 ${_time(recent?.addressMs)}\n'
      '最近播放 $mode　新播放器首帧 ${_time(recent?.frameMs)}\n'
        '预热状态 $warm　创建 ${_time(recent?.warmMs)}\n'
        '引擎等待 ${_time(recent?.engineMs)}\n'
      '输出初始化 ${_time(recent?.outputMs)}　打开指令 ${_time(recent?.openMs)}\n'
      '表面准备 ${_time(recent?.surfaceMs)}　视频参数观测 ${recent?.parameterTime ?? '—'}\n'
      '开始打开 ${_time(recent?.openStartMs)}　进入缓冲 ${_time(recent?.bufferStartMs)}\n'
      '$total\n'
      '启动缓冲信号累计 ${_time(recent?.bufferMs)}　参数到首帧 ${_time(recent?.renderMs)}\n'
      '前向上限 $capacity　${recent?.bufferPolicy ?? '—'}\n前 10 秒缓存暂停（采样） ${recent?.cacheSummary ?? '—'}\n'
      '播放就绪 ${_time(recent?.restartMs)}（各项有重叠）\n'
        '最近解码　$decoder\n'
        '解码 / 输出丢帧（采样）　${decoderDrops ?? '—'} / ${voDrops ?? '—'}\n${history.report}';
  }

  // Trim only decoded, evictable entries. Keep the foreground cache policy.
  static void _trimImages() {
    const limit = 48 * 1024 * 1024;
    final cache = PaintingBinding.instance.imageCache;
    final previous = cache.maximumSizeBytes;
    if (previous <= limit || cache.currentSizeBytes <= limit) return;
    try {
      cache.maximumSizeBytes = limit;
    } finally {
      cache.maximumSizeBytes = previous;
    }
  }

  static AppLifecycleListener? _lifecycle;
  static void begin() {
    if (!enabled) return;
    _start.start();
    _lifecycle ??= AppLifecycleListener(
      onHide: _trimImages,
    );
    WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) {
      unawaited(_detectProfile());
      // Also covers deep links, other initial tabs and an offline feed.
      Timer(const Duration(seconds: 2), _release);
    });
    afterFeed(warmCodecs);
  }

  static void _release() {
    if (!_secondary.isCompleted) _secondary.complete();
  }

  static void afterFeed(void Function() task) {
    if (!enabled || _secondary.isCompleted) {
      task();
    } else {
      _secondary.future.then((_) => task());
    }
  }

  static void afterFrame(void Function() task) {
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) => Timer.run(task));
    binding.ensureVisualUpdate();
  }

  static void displayed({bool cached = false, FeedMeasurement? timing,
      bool Function()? current}) {
    if (!enabled) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (current?.call() == false) return;
      if (timing != null && timing.eligible(true, visibleMs != null)) {
        requestMs = timing.sent;
        networkMs = timing.network;
        parseMs = timing.parse;
        feedRetries = timing.retries;
      }
      if (cached) {
        cachedMs ??= elapsed;
      } else {
        visibleMs ??= elapsed;
      }
      if (!_reported) {
        _reported = true;
        unawaited(send('pixelReady'));
      }
      if (!cached) _release();
    });
  }

  static bool _reported = false;
}
