import 'dart:async';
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

final class CoverMotion {
  int direction = 0;
  bool fast = false;
  bool _reversed = false;
  void update(double delta, double rowsPerSecond) {
    if (delta == 0) return;
    final next = delta.sign.toInt();
    _reversed = direction != 0 && direction != next;
    direction = next;
    fast = rowsPerSecond.abs() >= (fast ? 3 : 7.5);
  }
  bool ahead(double y, double height, double viewport, double stride) =>
      !fast && (direction == 1
          ? y >= viewport && y < viewport + stride
          : direction == -1 && y + height <= 0 && y + height > -stride);
}

class CoverViewport extends StatelessWidget {
  const CoverViewport({super.key, required this.window, required this.child, this.profile});
  final CoverWindow window;
  final Widget child;
  final bool? profile;

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollMetricsNotification>(
    onNotification: (event) {
      if (event.depth == 0) window.wake();
      return false;
    },
    child: CoverScope(window: window, profile: profile, child: child),
  );
}

class CoverScope extends InheritedWidget {
  const CoverScope({super.key, required this.window, required super.child, this.profile});
  final CoverWindow window;
  final bool? profile;
  @override
  bool updateShouldNotify(CoverScope oldWidget) =>
      oldWidget.window != window || oldWidget.profile != profile;
}

/// A parked miss schedules no frames. Scroll notifications wake the window
/// after layout, so a change of direction drops unstarted work immediately.
final class CoverWindow {
  static int missing = 0, sampled = 0, restored = 0;
  static String firstFour = '—';
  static final _clock = Stopwatch()..start();
  final _first = <_PixelCoverState, int>{};
  int _origin = 0;
  Timer? _firstProbe;
  bool _initial = true;
  bool _started = false;
  Timer? _prefetchDeadline;

  void _releasePrefetch() {
    if (_prefetchDeadline == null) return;
    _prefetchDeadline?.cancel();
    _prefetchDeadline = null;
    if (_waiting.isNotEmpty) wake();
  }

  // Four keys only. No extra provider resolves, decodes or downloads.
  void _startSample() {
    if (_started || _first.isEmpty || !_active) return;
    if (_first.length < 4) {
      _firstProbe ??= Timer(const Duration(seconds: 3), () {
        if (_started || !_active) return;
        _started = true;
        firstFour = '样本不足';
        _first.clear();
      });
      return;
    }
    _firstProbe?.cancel();
    _started = true;
    // Keep the scheduling deadline independent of diagnostic sample cadence.
    _prefetchDeadline = Timer(const Duration(milliseconds: 375), _releasePrefetch);
    void sample() {
      final elapsed = _clock.elapsedMilliseconds - _origin;
      for (final tile in _first.keys.toList()) {
        if (_first[tile] != -1) continue;
        if (!tile.mounted || !tile._visible()) {
          _first[tile] = -2;
        } else if (tile.widget.cached?.call() == true) {
          _first[tile] = elapsed;
        }
      }
      if (!_first.containsValue(-1)) _releasePrefetch();
      firstFour = _first.values.map((ms) => ms == -2 ? '移出' :
          ms >= 0 ? '$ms' : elapsed >= 3000 ? '超时' : '…').join(' / ');
      if (_first.containsValue(-1) && elapsed < 3000 && _active) {
        _firstProbe = Timer(const Duration(milliseconds: 75), sample);
      } else {
        _first.clear();
      }
    }
    sample();
  }
  final motion = CoverMotion();
  final _tiles = <_PixelCoverState>{};
  final _waiting = <_PixelCoverState>{};
  final _away = <_PixelCoverState>{};
  final _near = <_PixelCoverState>{};
  bool _active = true, _scheduled = false, _limited = false, _moving = false;
  double stride = 200;
  int _last = 0, _tick = 0;
  Timer? _probe;

  void visibility(bool show) {
    if (show == _active) return;
    _active = show;
    if (!show) {
      _probe?.cancel();
      _away.clear();
      _firstProbe?.cancel();
      _firstProbe = null;
      _prefetchDeadline?.cancel();
      _prefetchDeadline = null;
      if (_started && _first.isNotEmpty) firstFour = '中断';
      _first.clear();
      _away.addAll(_tiles.where((tile) => tile._visible() && !tile._waiting &&
          tile.widget.cached?.call() == true));
    } else {
      wake();
    }
  }

  void pressure() {
    _limited = true;
    _near.clear();
    // _away only references mounted tiles, never decoded image bytes.
  }

  void start() {
    _moving = true;
    _probe?.cancel();
    _last = 0;
    _limited = false;
  }

  void move(double delta) {
    final now = _clock.elapsedMicroseconds;
    final dt = _last == 0 ? 8333 : now - _last;
    _last = now;
    motion.update(delta, delta * 1000000 / (dt > 0 ? dt : 8333) / stride);
    if (_waiting.isNotEmpty) wake();
  }

  void stop() {
    _moving = false;
    motion.fast = false;
    wake();
    _probe?.cancel();
    if (!_active) return;
    _probe = Timer(const Duration(milliseconds: 300), () {
      for (final tile in _tiles) {
        if (!tile._visible() || tile.widget.cached == null) continue;
        sampled++;
        if (tile._waiting || !tile.widget.cached!()) missing++;
      }
    });
  }

  void wake() {
    if (_scheduled || !_active) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!_active) return;
      _tick++;
      _initial = false;
      _startSample();
      for (final tile in _away) {
        if (tile._visible() && tile.widget.cached?.call() == false) {
          tile._restore();
          restored++;
        }
      }
      _away.clear();
      if (_waiting.isEmpty) return;
      if (motion.fast) {
        // During a fling there is no speculative row. Skip all transforms
        // on alternate ticks and stop at the first visible miss on the rest.
        _near.clear();
        if (_tick.isOdd) return;
        for (final t in _waiting) {
          if (t._visible()) {
            t._admit();
            return;
          }
        }
        return;
      }
      _PixelCoverState? first, second;
      List<_PixelCoverState>? ahead;
      for (final t in _waiting) {
        final zone = t._zone(this);
        if (zone == _CoverZone.visible) {
          if (first == null) {
            first = t;
          } else if (second == null) {
            second = t;
          } else {
            // Remaining work must wait until the next frame anyway.
            wake();
            break;
          }
        } else if (!_limited && zone == _CoverZone.ahead) {
          (ahead ??= []).add(t);
        }
      }
      first?._admit();
      second?._admit();
      if (ahead == null) return;
      // A drag or reversal is explicit demand in the new direction. Only
      // delay speculative work while the first covers still have priority.
      if (_prefetchDeadline != null) {
        if (!_moving && !motion._reversed) return;
        _prefetchDeadline?.cancel();
        _prefetchDeadline = null;
      }
      // Only inspect previously admitted covers when there is an actual
      // lookahead candidate. Each visibility check walks to the viewport
      // and computes a transform, even during a height-only scroll update.
      if (_near.isNotEmpty) _near.removeWhere((t) => !t._ahead(this));
      var bytes = _near.fold<int>(0, (sum, tile) => sum + tile.widget.decodeBytes);
      // Keep both visible slots. Stagger two offscreen decodes during a drag.
      var slots = second != null ? 0 : first != null || _moving ? 1 : 2;
      for (final t in ahead) {
        if (_near.length >= 2) break;
        if (bytes + t.widget.decodeBytes > 2 * 1024 * 1024) continue;
        if (slots == 0) {
          wake(); // Only if at least one more request can fit next frame.
          break;
        }
        slots--;
        _near.add(t);
        bytes += t.widget.decodeBytes;
        t._admit();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void dispose() {
    _active = false;
    _probe?.cancel();
    _firstProbe?.cancel();
    _prefetchDeadline?.cancel();
    _first.clear();
    _tiles.clear();
    _waiting.clear();
    _near.clear();
    _away.clear();
  }
}

class PixelCover extends StatefulWidget {
  const PixelCover({
    super.key,
    required this.childBuilder,
    required this.placeholder,
    this.paced = true,
    this.decodeBytes = 1024 * 1024,
    this.cached,
  });

  final WidgetBuilder childBuilder;
  final WidgetBuilder placeholder;
  final bool paced;
  final int decodeBytes;
  final bool Function()? cached;

  @override
  State<PixelCover> createState() => _PixelCoverState();
}

enum _CoverZone { visible, ahead, outside }

class _PixelCoverState extends State<PixelCover> {
  static final _queue = CoverQueue();
  late final VoidCallback _admit = () {
    _window?._waiting.remove(this);
    if (mounted) setState(() => _waiting = false);
  };
  bool _waiting = false;
  bool _checked = false;

  bool _fast() => mounted && Scrollable.recommendDeferredLoadingForContext(context);

  // Also pace cache misses entering the grid during a slow drag. Initial
  // layout and already decoded covers remain synchronous.
  bool _moving() => Scrollable.maybeOf(context)?.position.isScrollingNotifier.value ?? false;

  CoverWindow? _window;
  int _generation = 0;
  void _restore() => setState(() => _generation++);

  bool _ahead(CoverWindow window) => _zone(window) == _CoverZone.ahead;
  bool _visible() => _zone(null) == _CoverZone.visible;
  _CoverZone _zone(CoverWindow? window) {
    if (!mounted) return _CoverZone.outside;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return _CoverZone.outside;
    final RenderObject? viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport is! RenderBox || !viewport.hasSize) return _CoverZone.visible;
    final y = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
    if (y < viewport.size.height && y + box.size.height > 0) return _CoverZone.visible;
    if (window != null &&
        window.motion.ahead(y, box.size.height, viewport.size.height, window.stride)) {
      return _CoverZone.ahead;
    }
    return _CoverZone.outside;
  }

  CoverScope? _scope;
  bool _paced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = context.dependOnInheritedWidgetOfExactType<CoverScope>();
    _bind();
  }

  @override
  void didUpdateWidget(PixelCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.paced != oldWidget.paced) _bind();
  }

  void _unbind() {
    final old = _window;
    if (old != null) {
      if (!old._started) old._first.remove(this);
      old._tiles.remove(this);
      old._waiting.remove(this);
      old._near.remove(this);
      old._away.remove(this);
    } else if (_waiting) {
      _queue.remove(_admit);
    }
  }

  void _bind() {
    final paced = _scope?.profile ?? widget.paced;
    final window = paced ? _scope?.window : null;
    if (_checked && _paced == paced && identical(_window, window)) return;
    final alreadyShown = _checked && !_waiting;
    _unbind();
    _checked = true;
    _paced = paced;
    _window = window;
    if (window != null) {
      window._tiles.add(this);
      if (!window._started && window._first.length < 4 && window._active) {
        if (window._first.isEmpty) window._origin = CoverWindow._clock.elapsedMilliseconds;
        window._first[this] = -1;
      }
      final immediate = window._initial && window._first.containsKey(this) && !_moving();
      _waiting = !alreadyShown && !immediate && widget.cached?.call() != true;
      if (_waiting) window._waiting.add(this);
      window.wake();
      return;
    }
    _waiting = !alreadyShown && paced && (_fast() || _moving()) && widget.cached?.call() != true;
    if (_waiting) _queue.add(_admit, _fast, visible: _visible);
  }

  @override
  void dispose() {
    _unbind();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _waiting
      ? widget.placeholder(context)
      : !widget.paced && _scope == null ? widget.childBuilder(context)
      : KeyedSubtree(key: ValueKey(_generation), child: widget.childBuilder(context));
}
