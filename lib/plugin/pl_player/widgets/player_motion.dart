import 'package:PiliPlus/common/widgets/pixel_frost.dart';
import 'package:PiliPlus/common/widgets/pixel_motion.dart';
import 'package:material_ui/material_ui.dart';

/// The seek indicator owns the multi-tap timer. Only animate its appearance.
/// Keep the same child subtree if the user changes motion preferences mid-tap.
class SeekHintFade extends StatelessWidget {
  const SeekHintFade({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = pixelDuration(context, 100);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: duration,
      builder: (context, value, child) =>
          Opacity(opacity: duration == Duration.zero ? 1 : value, child: child),
      child: child,
    );
  }
}

/// Gesture feedback stays opaque against the video, including in light mode.
class PlayerHint extends StatelessWidget {
  const PlayerHint({
    super.key,
    required this.visible,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    this.radius = 64,
  });

  final bool visible;
  final Widget child;
  final EdgeInsets padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      curve: Curves.easeInOut,
      opacity: visible ? 1 : 0,
      duration: pixelDuration(context, visible ? 100 : PixelMotion.exit),
      child: PixelFrost(
        color: const Color(0xFF282A2D),
        dark: true,
        strength: 0.8,
        borderRadius: BorderRadius.circular(radius),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
