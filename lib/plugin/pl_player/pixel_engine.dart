import 'dart:async';

import 'package:PiliPlus/utils/pixel_playback.dart';
import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:PiliPlus/plugin/pl_player/media3_player.dart';

typedef EngineOptions = ({int bufferMs, int bufferBytes});

/// An unopened Media3 instance. No media request or focus during preparation.
final class PixelEngine with WidgetsBindingObserver {
  PixelEngine._();
  static final instance = PixelEngine._();

  static EngineOptions options() => (
    bufferMs: (Pref.bufferSec * 1000).round(),
    bufferBytes: (Pref.bufferSize * 0x100000).round(),
  );

  static Future<Player> create(EngineOptions options) => Player.create(
    bufferMs: options.bufferMs, bufferBytes: options.bufferBytes,
  );

  static const _control = MethodChannel('PiliPixel/idleEngine');
  final _slot = EngineSlot<Player>(
    (player) => player.dispose(),
    lifetime: const Duration(seconds: 6),
  );
  Timer? _focusGrace;
  bool _attached = false;
  bool get _foreground => WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _attach() {
    if (_attached) return;
    _attached = true;
    WidgetsBinding.instance.addObserver(this);
    _control.setMethodCallHandler((call) async {
      if (call.method == 'discard') discard('系统限制');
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

  // Only overlap creation with an actual play request, never with feed scrolling.
  void onRequest() {
    if (!PixelRuntime.enabled) return;
    unawaited(prepare());
  }

  Future<Player?> take(EngineOptions config, PixelPlayback? trace) async {
    if (!_foreground) discard('非前台');
    final player = await _slot.take(config);
    trace?.warmStatus = _slot.status;
    trace?.warmMs = player == null ? null : _slot.creationMs;
    return player;
  }

  void discard([String reason = '已释放']) {
    _focusGrace?.cancel();
    _focusGrace = null;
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
