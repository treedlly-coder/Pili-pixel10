import 'dart:async';
import 'dart:io';
import 'dart:ui' show FlutterView, FramePhase, FrameTiming;

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/utils/pixel_playback.dart';
import 'package:PiliPlus/utils/pixel_policy.dart';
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

  static bool g5 = false;
  static Future<void> _detectProfile() async {
    try {
      g5 = await _channel.invokeMethod<bool>('pixelG5')
          .timeout(const Duration(seconds: 1)) ?? false;
    } on Exception {
      g5 = false;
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

  static PixelPlayback? firstPlay, latestPlay;

  static void record(PixelPlayback trace) {
    if (trace.frameMs != null) firstPlay ??= trace;
    latestPlay = trace;
  }
  static String decoder = '—';
  static int? voDrops, decoderDrops;
  static final _start = Stopwatch();
  static final _secondary = Completer<void>();
  static String cacheRead = '未读取', cacheWrite = '—';
  static int? requestMs, networkMs, parseMs, cachedMs, visibleMs;
  static int get elapsed => _start.elapsedMilliseconds;
  static String get summary {
    String time(int? ms) => ms == null ? '—' : '$ms ms';
    final caps = supported.isEmpty ? '自动' : supported.join(' / ');
    final recent = latestPlay;
    final bytes = recent?.forwardBytes;
    final capacity = bytes == null ? '—' : '${(bytes / VodBuffer.mib).toStringAsFixed(1)} MiB';
    final mode = recent == null ? '—' : recent.reused
        ? '复用输出' : recent.warmed ? '命中预热' : '按需创建';
    return '请求发出 ${time(requestMs)}　缓存显示 ${time(cachedMs)}\n'
        '首屏缓存 $cacheRead　最近写入 $cacheWrite\n'
        '网络及解析 ${time(networkMs)}　卡片处理 ${time(parseMs)}\n'
        '新列表显示 ${time(visibleMs)}\n1080p60 硬解能力　$caps\n'
        '滚动配置　${g5 ? 'Pixel 10 · G5' : '通用'}\n'
        '${scrollSample.report}\n'
      '首次新播放器首帧 ${time(firstPlay?.frameMs)}　最近点播地址 ${time(recent?.addressMs)}\n'
      '最近播放 $mode　新播放器首帧 ${time(recent?.frameMs)}\n'
        '预热状态 ${recent == null || recent.reused ? '—' : recent.warmStatus}　创建 ${time(recent?.warmMs)}\n'
        '引擎等待 ${time(recent?.engineMs)}\n'
      '输出初始化 ${time(recent?.outputMs)}　打开指令 ${time(recent?.openMs)}\n'
      '表面准备 ${time(recent?.surfaceMs)}　视频参数观测 ${recent?.parameterTime ?? '—'}\n'
      '开始打开 ${time(recent?.openStartMs)}　进入缓冲 ${time(recent?.bufferStartMs)}\n'
      '请求到${recent?.reused == true ? '复用就绪' : '首帧'} ${time(recent?.requestToReadyMs)}\n'
      '启动缓冲信号累计 ${time(recent?.bufferMs)}　参数到首帧 ${time(recent?.renderMs)}\n'
      '前向上限 $capacity　${recent?.bufferPolicy ?? '—'}\n前 10 秒缓存暂停（采样） ${recent?.cacheSummary ?? '—'}\n'
      '播放就绪 ${time(recent?.restartMs)}（各项有重叠）\n'
        '最近解码　$decoder\n'
        '解码 / 输出丢帧（采样）　${decoderDrops ?? '—'} / ${voDrops ?? '—'}';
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
    _lifecycle ??= AppLifecycleListener(onHide: _trimImages);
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

  static void displayed({bool cached = false}) {
    if (!enabled) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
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
