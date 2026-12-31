import 'package:PiliPlus/utils/pixel_theme.dart';
import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:material_ui/material_ui.dart' show ColorScheme;

/// A one-shot snapshot. Keep Flutter as the sole owner of live app metrics.
abstract final class PixelPerformance {
  static const _channel = MethodChannel('PiliNara');

  static Future<bool> open(ColorScheme colors) async {
    try {
      return await _channel.invokeMethod<bool>('pixelPerformance', {
        'version': PixelRuntime.version,
        ...pixelWindowTheme(colors),
        'sections': PixelRuntime.sections,
      }) == true;
    } on Exception {
      return false;
    }
  }
}
