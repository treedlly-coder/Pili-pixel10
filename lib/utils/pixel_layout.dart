/// The dock belongs to the stacked phone layout only. Always leave room for
/// tabs and a scrollable details pane below the 130 logical pixel transport.
bool usePortraitTransport({
  required bool fullscreen,
  required bool sideBySide,
  required double width,
  required double height,
  required double safeInsets,
  required double videoHeight,
  double extraHeight = 0,
}) => !fullscreen && !sideBySide && width >= 296 && height >= 540 &&
    height > width && height - safeInsets - videoHeight >= 260 + extraHeight;

/// Calculate each row using its actual font size. Android can scale a 12sp
/// line more aggressively than a 15sp heading at the same accessibility level.
double pixelCardTextHeight(double Function(double) scale) =>
    (16 + 2 * 1.36 * scale(15) + 1.35 * scale(14) + 1.50 * scale(12)).ceilToDouble();

double pixelCardWidth(double preference, double scaledTitle) =>
    scaledTitle >= 22 ? double.infinity : preference;

double pixelTimeHeight(double scaledTime) =>
    (scaledTime * 1.4 + 12).clamp(36.0, 76.0).toDouble();
