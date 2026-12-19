import 'dart:async';
import 'dart:io';
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:PiliPlus/build_config.dart';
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

  static void scroll(bool active, [double refreshRate = 60]) {
    if (!enabled) return;
    final binding = WidgetsBinding.instance;
    unawaited(send('pixelScroll', active));
    _detach?.cancel();
    if (active) {
      if (!_listening) binding.addTimingsCallback(_frames);
      _listening = true;
      binding.addPostFrameCallback((_) => scrollSample.start(
        binding.currentSystemFrameTimeStamp.inMicroseconds, refreshRate,
      ));
    } else if (_listening) {
      binding.addPostFrameCallback((_) => scrollSample.stop(
        binding.currentSystemFrameTimeStamp.inMicroseconds,
      ));
      binding.ensureVisualUpdate();
      _detach = Timer(const Duration(milliseconds: 1500), () {
        binding.removeTimingsCallback(_frames);
        _listening = false;
      });
    }
  }

  static int? addressMs, firstFrameMs;
  static String decoder = '—';
  static int? voDrops, decoderDrops;
  static final _start = Stopwatch();
  static final _secondary = Completer<void>();
  static int? requestMs, networkMs, parseMs, cachedMs, visibleMs;
  static int get elapsed => _start.elapsedMilliseconds;
  static String get summary {
    String time(int? ms) => ms == null ? '—' : '$ms ms';
    final caps = supported.isEmpty ? '自动' : supported.join(' / ');
    final sample = scrollSample;
    final slow = sample.frames == 0 ? '—' :
        '${sample.slow}/${sample.frames} 帧（${(100 * sample.slow / sample.frames).toStringAsFixed(1)}%）';
    return '请求发出 ${time(requestMs)}　缓存显示 ${time(cachedMs)}\n'
        '网络及解析 ${time(networkMs)}　卡片处理 ${time(parseMs)}\n'
        '新列表显示 ${time(visibleMs)}\n1080p60 硬解能力　$caps\n'
        '推荐滚动超预算　$slow\n'
        '点播地址 ${time(addressMs)}　新播放器首帧 ${time(firstFrameMs)}\n'
        '最近解码　$decoder\n'
        '解码 / 输出丢帧（采样）　${decoderDrops ?? '—'} / ${voDrops ?? '—'}';
  }

  static void begin() {
    if (!enabled) return;
    _start.start();
    WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) {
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
