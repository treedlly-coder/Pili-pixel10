import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/utils/pixel_playback.dart';
import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';

typedef EngineOptions = ({String syncMode, String audio, String autosync});

/// Holds an unopened mpv context. Never constructs a widget, requests audio
/// focus, creates a Surface or passes a URL to the player in the idle path.
final class PixelEngine with WidgetsBindingObserver {
  PixelEngine._();
  static final instance = PixelEngine._();

  static EngineOptions options() => (
    syncMode: Pref.videoSync,
    audio: Platform.isAndroid ? Pref.audioOutput : '',
    autosync: Pref.autosync,
  );

  static Future<Player> create(EngineOptions options) => Player.create(
    configuration: PlayerConfiguration(
      logLevel: kDebugMode ? .warn : .error,
      options: {
        'video-sync': options.syncMode,
        if (Platform.isAndroid) 'ao': options.audio,
        if (options.autosync != '0') 'autosync': options.autosync,
      },
    ),
  );

  static const _control = MethodChannel('PiliPixel/idleEngine');
  final _slot = EngineSlot<Player>((player) => player.dispose());
  Timer? _delay;
  Timer? _focusGrace;
  bool _attached = false;
  bool _attempted = false;
  bool get _foreground => WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _attach() {
    if (_attached) return;
    _attached = true;
    WidgetsBinding.instance.addObserver(this);
    _control.setMethodCallHandler((call) async {
      if (call.method == 'discard') discard('系统限制');
    });
  }

  void afterFeed(bool Function() idle) {
    if (!PixelRuntime.enabled || _attempted || _delay != null || !_foreground) return;
    _attach();
    _delay = Timer(const Duration(milliseconds: 650), () {
      _delay = null;
      if (_attempted || !_foreground || !idle()) return;
      _attempted = true;
      unawaited(prepare());
    });
  }

  Future<bool> _allowed() async {
    if (!_foreground) return false;
    final ok = await _control.invokeMethod<bool>('allowed')
        .timeout(const Duration(milliseconds: 350));
    return ok == true && _foreground;
  }

  Future<void> prepare() async {
    if (!PixelRuntime.enabled || !_foreground || _slot.busy) return;
    _attach();
    try {
      final config = options();
      await _slot.prepare(config, _allowed, () => create(config));
    } catch (_) {
      discard('初始化失败');
    }
  }

  // The address request can overlap initialization if the tap beats the idle timer.
  void onRequest() {
    if (!PixelRuntime.enabled) return;
    _delay?.cancel();
    _delay = null;
    _attempted = true;
    unawaited(prepare());
  }

  Future<Player?> take(EngineOptions config, PixelPlayback? trace) async {
    _attempted = true;
    _delay?.cancel();
    _delay = null;
    if (!_foreground) discard('非前台');
    final player = await _slot.take(config);
    trace?.warmStatus = _slot.status;
    trace?.warmMs = player == null ? null : _slot.creationMs;
    return player;
  }

  void discard([String reason = '已释放']) {
    _focusGrace?.cancel();
    _focusGrace = null;
    _delay?.cancel();
    _delay = null;
    _slot.clear(reason);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _focusGrace?.cancel();
    _focusGrace = null;
    if (state == AppLifecycleState.resumed) return;
    if (state == AppLifecycleState.inactive && _slot.ready) {
      // Brief focus changes can precede navigation. Never warm or claim here.
      _focusGrace = Timer(const Duration(milliseconds: 500), () => discard('失去焦点'));
      return;
    }
    discard('非前台');
  }

  @override
  void didHaveMemoryPressure() => discard('内存压力');
}
