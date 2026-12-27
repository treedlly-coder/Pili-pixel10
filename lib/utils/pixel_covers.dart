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
  void update(double delta, double rowsPerSecond) {
    if (delta == 0) return;
    direction = delta.sign.toInt();
    fast = rowsPerSecond.abs() >= (fast ? 3 : 7.5);
  }
  bool ahead(double y, double height, double viewport, double stride) =>
      !fast && (direction == 1
          ? y >= viewport && y < viewport + stride
          : direction == -1 && y + height <= 0 && y + height > -stride);
}

class CoverScope extends InheritedWidget {
  const CoverScope({super.key, required this.window, required super.child});
  final CoverWindow window;
  @override
  bool updateShouldNotify(CoverScope oldWidget) => oldWidget.window != window;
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

  // Four keys only. No extra provider resolves, decodes or downloads.
  void _startSample() {
    if (_started || _first.length != 4 || !_active) return;
    _started = true;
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
  final _away = <_PixelCoverState>{};
  final _near = <_PixelCoverState>{};
  bool _active = true, _scheduled = false, _limited = false;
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
    _away.clear();
  }

  void start() {
    _probe?.cancel();
    _last = 0;
    _limited = false;
  }

  void move(double delta) {
    final now = _clock.elapsedMicroseconds;
    final dt = _last == 0 ? 8333 : now - _last;
    _last = now;
    motion.update(delta, delta * 1000000 / (dt > 0 ? dt : 8333) / stride);
    if (_tiles.any((t) => t._waiting)) wake();
  }

  void stop() {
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
      _near.removeWhere((t) => !t._ahead(this));
      final visible = <_PixelCoverState>[], near = <_PixelCoverState>[];
      for (final t in _tiles) {
        if (!t._waiting) continue;
        if (t._visible()) {
          visible.add(t);
        } else if (!_limited && !motion.fast && t._ahead(this)) {
          near.add(t);
        }
      }
      final max = motion.fast ? (_tick.isEven ? 1 : 0) : 2;
      for (final t in visible.take(max)) {
        t._admit();
      }
      if (visible.length > max) {
        if (!motion.fast) wake();
        return;
      }
      var bytes = _near.fold<int>(0, (sum, tile) => sum + tile.widget.decodeBytes);
      for (final t in near.take(max - visible.length)) {
        if (_near.length >= 2 || bytes + t.widget.decodeBytes > 2 * 1024 * 1024) break;
        _near.add(t);
        bytes += t.widget.decodeBytes;
        t._admit();
      }
      if (near.isNotEmpty && visible.length == max && _near.length < 2) wake();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void dispose() {
    _active = false;
    _probe?.cancel();
    _firstProbe?.cancel();
    _first.clear();
    _tiles.clear();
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

  CoverWindow? _window;
  int _generation = 0;
  void _restore() => setState(() => _generation++);

  bool _ahead(CoverWindow window) => _visible(ahead: window);

  bool _visible({CoverWindow? ahead}) {
    if (!mounted) return false;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final RenderObject? viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport is! RenderBox || !viewport.hasSize) return ahead == null;
    final y = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
    if (ahead != null) {
      return ahead.motion.ahead(y, box.size.height, viewport.size.height, ahead.stride);
    }
    return y < viewport.size.height && y + box.size.height > 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_checked) return;
    _checked = true;
    if (widget.paced) {
      final window = _window = context.dependOnInheritedWidgetOfExactType<CoverScope>()?.window;
      if (window != null) {
        window._tiles.add(this);
        if (!window._started && window._first.length < 4 && window._active) {
          if (window._first.isEmpty) window._origin = CoverWindow._clock.elapsedMilliseconds;
          window._first[this] = -1;
        }
        final immediate = window._initial && window._first.containsKey(this) && !_moving();
        _waiting = !immediate && widget.cached?.call() != true;
        window.wake();
        return;
      }
    }
    _waiting = widget.paced && (_fast() || _moving()) && widget.cached?.call() != true;
    if (_waiting) _queue.add(_admit, _fast, visible: _visible);
  }

  @override
  void dispose() {
    final window = _window;
    if (window != null && !window._started) window._first.remove(this);
    _window?._tiles.remove(this);
    _window?._near.remove(this);
    _window?._away.remove(this);
    if (_waiting && _window == null) _queue.remove(_admit);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _waiting
      ? widget.placeholder(context)
      : _window == null ? widget.childBuilder(context)
      : KeyedSubtree(key: ValueKey(_generation), child: widget.childBuilder(context));
}
