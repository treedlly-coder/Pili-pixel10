import 'package:material_ui/material_ui.dart';

/// A solid tonal surface with the single, shared noise tile from study B.
/// No backdrop sampling, animation controller or offscreen blur pass.
class PixelFrost extends StatelessWidget {
  const PixelFrost({
    super.key,
    required this.child,
    this.color,
    this.borderRadius = BorderRadius.zero,
    this.strength = 1,
    this.dark,
  }) : assert(strength >= 0 && strength <= 1);

  final Widget child;
  final Color? color;
  final BorderRadius borderRadius;
  final double strength;
  final bool? dark;

  static const grain = AssetImage('assets/images/pixel_frost.png');

  static BoxDecoration decoration(
    BuildContext context, {
    Color? color,
    BorderRadius borderRadius = BorderRadius.zero,
    double strength = 1,
    bool? dark,
  }) {
    final colors = ColorScheme.of(context);
    final isDark = dark ?? colors.brightness == Brightness.dark;
    final base = color ?? colors.surfaceContainerLow;
    final contrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    if (contrast ||
        strength <= 0 ||
        (colors.surface == Colors.black && dark == null)) {
      return BoxDecoration(color: base, borderRadius: borderRadius);
    }
    Color tint(Color shade, double alpha) => Color.alphaBlend(
      shade.withValues(alpha: alpha * strength),
      base,
    );
    return BoxDecoration(
      borderRadius: borderRadius,
      gradient: LinearGradient(
        begin: const Alignment(-1, -.36),
        end: const Alignment(1, .36),
        colors: [
          tint(colors.primary, isDark ? .095 : .105),
          tint(Colors.white, isDark ? .028 : .42),
          tint(colors.tertiary, isDark ? .074 : .085),
        ],
        stops: const [0, .54, 1],
      ),
      image: DecorationImage(
        image: grain,
        scale: 2,
        fit: BoxFit.none,
        alignment: Alignment.topLeft,
        repeat: ImageRepeat.repeat,
        filterQuality: FilterQuality.low,
        opacity: (isDark ? .034 : .044) * strength,
      ),
      border: Border.all(
        width: .5,
        color: Colors.white.withValues(alpha: strength * (isDark ? .12 : .68)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: decoration(
      context,
      color: color,
      borderRadius: borderRadius,
      strength: strength,
      dark: dark,
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}
