/// The dock belongs to the stacked phone layout only. Always leave room for
/// tabs and a scrollable details pane below the 130 logical pixel transport.
bool usePortraitTransport({
  required bool fullscreen,
  required bool sideBySide,
  required double width,
  required double height,
  required double safeInsets,
  required double videoHeight,
}) => !fullscreen && !sideBySide && width >= 296 && height >= 540 &&
    height > width && height - safeInsets - videoHeight >= 260;
