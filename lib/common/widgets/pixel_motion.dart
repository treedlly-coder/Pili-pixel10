import 'package:PiliPlus/common/widgets/pixel_frost.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

Duration pixelDuration(BuildContext context, int milliseconds) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);

abstract final class PixelMotion {
  static const barHeight = 58.0;
  static const press = 90;
  static const shape = 180;
  static const enter = 220;
  static const exit = 160;
  static const travel = 230;
  static const settle = Curves.easeOutCubic;
  static Duration bar(BuildContext context, bool visible) =>
      pixelDuration(context, visible ? enter : exit);
}

/// One interruptible selection indicator. Slots keep their full hit area
/// and accessibility label throughout the transition.
class PixelNavigation extends StatelessWidget {
  const PixelNavigation({
    super.key,
    required this.selected,
    required this.labels,
    required this.icon,
    required this.onSelect,
  });
  final int selected;
  final List<String> labels;
  final Widget Function(int, bool) icon;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return PixelFrost(
      color: colors.surfaceContainerLow,
      child: SafeArea(
        top: false,
        maintainBottomViewPadding: true,
        child: SizedBox(
          height: PixelMotion.barHeight,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final slot = constraints.maxWidth / labels.length;
              return Stack(
                fit: StackFit.expand,
                children: [
                  IgnorePointer(
                    child: RepaintBoundary(
                      child: TweenAnimationBuilder<Offset>(
                        key: ValueKey((reduced, labels.length)),
                        duration: pixelDuration(context, PixelMotion.travel),
                        curve: PixelMotion.settle,
                        tween: _IndicatorTween(selected),
                        builder: (context, value, _) {
                          final x = rtl
                              ? labels.length - 1 - value.dx
                              : value.dx;
                          final stretch = value.dy;
                          final width = math.max(
                            0.0,
                            math.min(slot - 4, 64.0 + 15 * stretch),
                          );
                          return Align(
                            alignment: Alignment.centerLeft,
                            child: Transform.translate(
                              offset: Offset((x + .5) * slot - width / 2, 0),
                              child: DecoratedBox(
                                decoration: ShapeDecoration(
                                  color: colors.primaryContainer,
                                  shape: const StadiumBorder(),
                                ),
                                child: SizedBox(
                                  width: width,
                                  height: 36 - 2 * stretch,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < labels.length; i++)
                        Expanded(
                          child: _Destination(
                            label: labels[i],
                            active: selected == i,
                            onTap: () => onSelect(i),
                            child: icon(i, selected == i),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// dx is the fractional tab index. dy describes expansion within this trip,
/// independent of the number of slots crossed. A retarget starts at the
/// current width and center instead of collapsing back to a slot boundary.
class _IndicatorTween extends Tween<Offset> {
  _IndicatorTween(int selected) : super(end: Offset(selected.toDouble(), 0));

  @override
  Offset lerp(double t) {
    final start = begin!;
    final phase = math.asin(start.dy.clamp(0.0, 1.0));
    return Offset(
      start.dx + (end!.dx - start.dx) * t,
      math.sin(phase + (math.pi - phase) * t),
    );
  }
}

/// The PageView stays mounted. Only the already selected page enters, with
/// no intermediate tab, offstage duplicate or additional controller fetch.
class PixelPageEntrance extends StatefulWidget {
  const PixelPageEntrance({
    super.key,
    required this.selected,
    required this.child,
  });
  final int selected;
  final Widget child;

  @override
  State<PixelPageEntrance> createState() => _PixelPageEntranceState();
}

class _PixelPageEntranceState extends State<PixelPageEntrance>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: PixelMotion.exit),
  );
  late final _curve = _progress.drive(CurveTween(curve: PixelMotion.settle));
  late final _opacity = _curve.drive(Tween(begin: .84, end: 1.0));
  double _delta = 0;

  @override
  void didUpdateWidget(PixelPageEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected == oldWidget.selected) return;
    _delta = widget.selected > oldWidget.selected ? 8 : -8;
    if (!MediaQuery.disableAnimationsOf(context)) _progress.forward(from: 0);
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final dx = Directionality.of(context) == TextDirection.rtl
        ? -_delta
        : _delta;
    return FadeTransition(
      opacity: reduce ? const AlwaysStoppedAnimation(1.0) : _opacity,
      child: AnimatedBuilder(
        animation: _curve,
        child: widget.child,
        builder: (_, child) => Transform.translate(
          offset: Offset(reduce ? 0 : dx * (1 - _curve.value), 0),
          child: child,
        ),
      ),
    );
  }
}

class _Destination extends StatefulWidget {
  const _Destination({
    required this.label,
    required this.active,
    required this.onTap,
    required this.child,
  });
  final String label;
  final bool active;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_Destination> createState() => _DestinationState();
}

class _DestinationState extends State<_Destination> {
  bool pressed = false;
  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final icon = IconTheme.merge(
      data: IconThemeData(
        size: 25,
        color: widget.active
            ? colors.onPrimaryContainer
            : colors.onSurfaceVariant,
      ),
      child: widget.child,
    );
    return Semantics(
      label: widget.label,
      selected: widget.active,
      button: true,
      child: Tooltip(
        message: widget.label,
        excludeFromSemantics: true,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: widget.onTap,
          enableFeedback: false,
          onHighlightChanged: (value) {
            if (mounted && pressed != value) setState(() => pressed = value);
          },
          child: Center(
            child: reduced
                ? icon
                : AnimatedScale(
                    scale: pressed
                        ? .91
                        : widget.active
                        ? 1.06
                        : 1,
                    duration: pixelDuration(
                      context,
                      pressed ? PixelMotion.press : PixelMotion.enter,
                    ),
                    curve: pressed ? Curves.easeOut : Curves.easeOutBack,
                    child: icon,
                  ),
          ),
        ),
      ),
    );
  }
}
