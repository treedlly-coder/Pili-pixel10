import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:material_ui/material_ui.dart' show Brightness, ColorScheme;

/// A one-shot snapshot. Keep Flutter as the sole owner of live app metrics.
abstract final class PixelPerformance {
  static const _channel = MethodChannel('PiliNara');

  static Future<bool> open(ColorScheme colors) async {
    try {
      return await _channel.invokeMethod<bool>('pixelPerformance', {
        'version': PixelRuntime.version,
        'dark': colors.brightness == Brightness.dark,
        'colors': {
          'primary': colors.primary.toARGB32(),
          'onPrimary': colors.onPrimary.toARGB32(),
          'primaryContainer': colors.primaryContainer.toARGB32(),
          'onPrimaryContainer': colors.onPrimaryContainer.toARGB32(),
          'surface': colors.surface.toARGB32(),
          'onSurface': colors.onSurface.toARGB32(),
          'surfaceContainer': colors.surfaceContainer.toARGB32(),
          'onSurfaceVariant': colors.onSurfaceVariant.toARGB32(),
          'outlineVariant': colors.outlineVariant.toARGB32(),
        },
        'sections': PixelRuntime.sections,
      }) == true;
    } on Exception {
      return false;
    }
  }
}
