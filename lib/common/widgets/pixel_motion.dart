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
  const PixelNavigation({super.key, required this.selected, required this.labels,
    required this.icon, required this.onSelect});
  final int selected;
  final List<String> labels;
  final Widget Function(int, bool) icon;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Material(
      color: colors.surfaceContainerLow,
      child: SafeArea(
        top: false, maintainBottomViewPadding: true,
        child: SizedBox(
          height: PixelMotion.barHeight,
          child: LayoutBuilder(builder: (context, constraints) {
            final slot = constraints.maxWidth / labels.length;
            return Stack(fit: StackFit.expand, children: [
              IgnorePointer(child: RepaintBoundary(
                child: TweenAnimationBuilder<double>(
                  key: ValueKey((reduced, labels.length)),
                  duration: pixelDuration(context, PixelMotion.travel),
                  curve: PixelMotion.settle,
                  tween: Tween<double>(end: selected.toDouble()),
                  builder: (context, value, _) {
                    final x = rtl ? labels.length - 1 - value : value;
                    final stretch = math.sin(math.pi * value).abs();
                    final width = math.min(slot - 4, 64.0 + 15 * stretch);
                    return Align(
                      alignment: Alignment.centerLeft,
                      child: Transform.translate(
                        offset: Offset((x + .5) * slot - width / 2, 0),
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            color: colors.primaryContainer,
                            shape: const StadiumBorder(),
                          ),
                          child: SizedBox(width: width, height: 36 - 2 * stretch),
                        ),
                      ),
                    );
                  },
                ),
              )),
              Row(children: [
                for (var i = 0; i < labels.length; i++)
                  Expanded(child: _Destination(
                    label: labels[i], active: selected == i,
                    onTap: () => onSelect(i),
                    child: icon(i, selected == i),
                  )),
              ]),
            ]);
          }),
        ),
      ),
    );
  }
}

class _Destination extends StatefulWidget {
  const _Destination({required this.label, required this.active,
    required this.onTap, required this.child});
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
      data: IconThemeData(size: 25, color: widget.active
          ? colors.onPrimaryContainer : colors.onSurfaceVariant),
      child: widget.child,
    );
    return Semantics(
      label: widget.label, selected: widget.active, button: true,
      child: Tooltip(
        message: widget.label, excludeFromSemantics: true,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: widget.onTap,
          enableFeedback: false,
          onHighlightChanged: (value) {
            if (mounted && pressed != value) setState(() => pressed = value);
          },
          child: Center(child: reduced ? icon : AnimatedScale(
            scale: pressed ? .91 : widget.active ? 1.06 : 1,
            duration: pixelDuration(context, pressed ? PixelMotion.press : PixelMotion.enter),
            curve: pressed ? Curves.easeOut : Curves.easeOutBack,
            child: icon,
          )),
        ),
      ),
    );
  }
}
