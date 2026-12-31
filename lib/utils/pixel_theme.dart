import 'package:material_ui/material_ui.dart' show Brightness, ColorScheme;

/// Both native windows follow the active app scheme, including explicit overrides.
Map<String, Object> pixelWindowTheme(ColorScheme colors) => {
  'dark': colors.brightness == Brightness.dark,
  'colors': <String, int>{
    'primary': colors.primary.toARGB32(),
    'onPrimary': colors.onPrimary.toARGB32(),
    'primaryContainer': colors.primaryContainer.toARGB32(),
    'onPrimaryContainer': colors.onPrimaryContainer.toARGB32(),
    'surface': colors.surface.toARGB32(),
    'onSurface': colors.onSurface.toARGB32(),
    'surfaceContainer': colors.surfaceContainer.toARGB32(),
    'onSurfaceVariant': colors.onSurfaceVariant.toARGB32(),
    'outlineVariant': colors.outlineVariant.toARGB32(),
    'secondary': colors.secondary.toARGB32(),
    'onSecondary': colors.onSecondary.toARGB32(),
    'secondaryContainer': colors.secondaryContainer.toARGB32(),
    'onSecondaryContainer': colors.onSecondaryContainer.toARGB32(),
    'tertiary': colors.tertiary.toARGB32(),
    'onTertiary': colors.onTertiary.toARGB32(),
    'tertiaryContainer': colors.tertiaryContainer.toARGB32(),
    'onTertiaryContainer': colors.onTertiaryContainer.toARGB32(),
    'surfaceContainerLow': colors.surfaceContainerLow.toARGB32(),
    'surfaceContainerHigh': colors.surfaceContainerHigh.toARGB32(),
    'surfaceContainerHighest': colors.surfaceContainerHighest.toARGB32(),
    'outline': colors.outline.toARGB32(),
    'error': colors.error.toARGB32(),
    'onError': colors.onError.toARGB32(),
    'errorContainer': colors.errorContainer.toARGB32(),
    'onErrorContainer': colors.onErrorContainer.toARGB32(),
  },
};
