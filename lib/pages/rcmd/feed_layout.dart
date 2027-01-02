import 'package:flutter/widgets.dart';

/// The collapsing app bar changes only the viewport height. Keep the scroll
/// view and its sliver delegates intact while it moves. The viewport still
/// receives new constraints, including the height used for cover admission.
class FeedWidthBuilder extends StatelessWidget {
  const FeedWidthBuilder({super.key, required this.builder});

  final Widget Function(double availableWidth) builder;

  @override
  Widget build(BuildContext context) {
    // Local to this build: a new theme, text scale or parent configuration
    // invalidates the cached child even when its width has not changed.
    double? width;
    Widget? view;
    return LayoutBuilder(
      builder: (_, constraints) {
        if (view == null || width != constraints.maxWidth) {
          width = constraints.maxWidth;
          view = builder(constraints.maxWidth);
        }
        return view!;
      },
    );
  }
}
