import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/widgets.dart';

/// Only hold callbacks for tiles that are still mounted.
final class CoverQueue {
  final _pending = <VoidCallback, ({
    bool Function() fast, bool Function()? visible, int since,
  })>{};
  int _tick = 0;
  int _lastFast = -2;
  int? _scheduled;

  void add(VoidCallback show, bool Function() fast, {bool Function()? visible}) {
    _pending.putIfAbsent(show, () => (fast: fast, visible: visible, since: _tick));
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
    // Test each tile independently. Prefer the viewport to the cache extent
    // when the list stops. No geometry work while rapidly flinging.
    final ready = <VoidCallback>[];
    final nearby = <VoidCallback>[];
    for (final item in _pending.entries) {
      final value = item.value;
      if (value.fast()) {
        if (_tick - value.since >= 4 && _tick - _lastFast >= 2 &&
            nearby.isEmpty && ready.isEmpty) {
          // Keep flings from starting a burst of decodes on adjacent frames.
          _lastFast = _tick;
          nearby.add(item.key);
          break;
        }
        continue;
      }
      if (value.visible?.call() ?? true) {
        ready.add(item.key);
        if (ready.length == 2) break;
      } else if (nearby.length < 2) {
        nearby.add(item.key);
      }
    }
    for (final show in ready.followedBy(nearby).take(2)) {
      if (_pending.remove(show) != null) show();
    }
    _schedule();
  }
}

/// Keys only. Consult Flutter for actual decoded image availability.
final class CoverKeyIndex {
  CoverKeyIndex({this.limit = 64}) : assert(limit > 0);
  final int limit;
  final _keys = <(String, int), Object>{};

  void record(String url, int height, Object key) {
    forget(url, height);
    if (_keys.length >= limit) _keys.remove(_keys.keys.first);
    _keys[(url, height)] = key;
  }

  void forget(String url, int height) => _keys.remove((url, height));

  String? cached(String primary, String fallback, int height, bool Function(Object) ready) {
    String? hit(String url) {
      final key = _keys[(url, height)];
      if (key == null || !ready(key)) return null;
      record(url, height, key);
      return url;
    }
    return hit(primary) ?? (primary == fallback ? null : hit(fallback));
  }
}

class PixelCover extends StatefulWidget {
  const PixelCover({
    super.key,
    required this.childBuilder,
    required this.placeholder,
    this.paced = true,
    this.cached,
  });

  final WidgetBuilder childBuilder;
  final WidgetBuilder placeholder;
  final bool paced;
  final bool Function()? cached;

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

  bool _fast() => mounted && Scrollable.recommendDeferredLoadingForContext(context);

  // Also pace cache misses entering the grid during a slow drag. Initial
  // layout and already decoded covers remain synchronous.
  bool _moving() => Scrollable.maybeOf(context)?.position.isScrollingNotifier.value ?? false;

  bool _visible() {
    if (!mounted) return false;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final RenderObject? viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport is! RenderBox || !viewport.hasSize) return true;
    final y = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
    return y < viewport.size.height && y + box.size.height > 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_checked) return;
    _checked = true;
    _waiting = widget.paced && (_fast() || _moving()) && widget.cached?.call() != true;
    if (_waiting) _queue.add(_admit, _fast, visible: _visible);
  }

  @override
  void dispose() {
    if (_waiting) _queue.remove(_admit);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _waiting
      ? widget.placeholder(context)
      : widget.childBuilder(context);
}
