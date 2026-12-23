import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;
import 'package:material_ui/material_ui.dart';

Duration pixelDuration(BuildContext context, int milliseconds) =>
    MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Duration(milliseconds: milliseconds);

/// A short scale response. Only the selected destination animates.
class PixelDestinationIcon extends StatelessWidget {
  const PixelDestinationIcon({super.key, required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: active ? 1.08 : 1.0),
      duration: const Duration(milliseconds: 320),
      curve: active ? const _SelectionSpring() : Curves.easeOut,
      builder: (_, value, icon) => Transform.scale(scale: value, child: icon),
      child: child,
    );
  }
}

class _SelectionSpring extends Curve {
  const _SelectionSpring();

  static final _spring = SpringSimulation(
    const SpringDescription(mass: 1, stiffness: 530, damping: 28),
    0, 1, 0,
  );

  @override
  double transformInternal(double t) => _spring.x(t * 0.32);
}
