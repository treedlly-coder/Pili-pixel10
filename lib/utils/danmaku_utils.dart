import 'dart:ui' show Color;


abstract final class DmUtils {
  static Color decimalToColor(int decimalColor) =>
      Color(decimalColor | 0xFF000000);

}
