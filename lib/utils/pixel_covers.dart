import 'package:flutter/widgets.dart';

/// One queue for all the rows of a fling. Skip short-lived tiles and admit
/// at most a two-column row per frame during a fast fling.
final class CoverQueue {
  final _pending = <VoidCallback, ({bool Function() fast, int since})>{};
  int _tick = 0;
  int? _scheduled;

  void add(VoidCallback show, bool Function() fast) {
    _pending.putIfAbsent(show, () => (fast: fast, since: _tick));
    _schedule();
  }

  void remove(VoidCallback show) {
    _pending.remove(show);
    if (_pending.isEmpty && _scheduled != null) {
      WidgetsBinding.instance.cancelFrameCallbackWithId(_scheduled!);
      _scheduled = null;
    }
  }

  void _schedule() {
    if (_pending.isNotEmpty) {
      _scheduled ??= WidgetsBinding.instance.scheduleFrameCallback(_drain);
    }
  }

  void _drain(Duration _) {
    _scheduled = null;
    if (_pending.isEmpty) return;
    _tick++;
    final first = _pending.values.first;
    final fast = first.fast();
    // Give transient rows up to four frames to leave the viewport.
    // Admit one tile per frame during flings and two as scrolling settles.
    if (fast && _tick - first.since < 4) {
      _schedule();
      return;
    }
    final limit = fast ? 1 : 2;
    for (var n = 0; n < limit && _pending.isNotEmpty; n++) {
      final show = _pending.keys.first;
      _pending.remove(show);
      show();
    }
    _schedule();
  }
}

/// A fully visible or already admitted image never returns to a placeholder.
class PixelCover extends StatefulWidget {
  const PixelCover({
    super.key,
    required this.child,
    required this.placeholder,
  });

  final Widget child;
  final WidgetBuilder placeholder;

  @override
  State<PixelCover> createState() => _PixelCoverState();
}

class _PixelCoverState extends State<PixelCover> {
  static final _queue = CoverQueue();
  late final VoidCallback _admit = () {
    if (mounted) setState(() => _waiting = false);
  };
  bool _waiting = false;
  bool _checked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_checked) return;
    _checked = true;
    _waiting = Scrollable.recommendDeferredLoadingForContext(context);
    if (_waiting) {
      _queue.add(_admit, () =>
          mounted && Scrollable.recommendDeferredLoadingForContext(context));
    }
  }

  @override
  void dispose() {
    if (_waiting) _queue.remove(_admit);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _waiting
      ? widget.placeholder(context)
      : widget.child;
}
