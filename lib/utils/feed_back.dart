import 'dart:async';

import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/services.dart' show HapticFeedback;

bool enableFeedback = Pref.feedBackEnable;
enum PixelTouch { tick, toggleOn, toggleOff, arm, disarm, confirm, hold }

void pixelTouch(PixelTouch event) {
  if (!enableFeedback) return;
  if (PixelRuntime.enabled) {
    unawaited(PixelRuntime.send('pixelHaptic', event.name));
  } else if (event == PixelTouch.tick) {
    HapticFeedback.lightImpact();
  } else if (event == PixelTouch.confirm || event == PixelTouch.hold) {
    HapticFeedback.mediumImpact();
  }
}

void feedBack() => pixelTouch(PixelTouch.tick);
