import 'dart:async';

import 'package:PiliPlus/utils/pixel_interaction.dart';
import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

bool enableFeedback = Pref.feedBackEnable;
enum PixelTouch { tick, soft, toggleOn, toggleOff, arm, disarm, confirm, hold, transport }

final _gate = PixelTouchGate();
final _clock = Stopwatch()..start();

void pixelTouch(PixelTouch event) {
  if (!PixelRuntime.enabled || !_gate.allow(
    event.name,
    _clock.elapsedMilliseconds,
    enabled: enableFeedback,
    resumed: WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
  )) return;
  unawaited(PixelRuntime.send('pixelHaptic', event.name));
}

/// Capture the originating route, not just the URL (two videos can share one).
final class PixelActionTouch {
  final _route = Get.routing.route;
  final _start = _clock.elapsedMilliseconds;

  bool get current => _route?.isCurrent == true &&
      identical(_route, Get.routing.route) && _clock.elapsedMilliseconds - _start < 2500;
}

void feedBack() => pixelTouch(PixelTouch.tick);
