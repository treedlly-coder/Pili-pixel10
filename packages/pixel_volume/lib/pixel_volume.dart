import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

final class MediaLevel {
  const MediaLevel(this.index, this.low, this.high, this.route, this.fixed, [this.muted = false]);
  final int index, low, high;
  final String route;
  final bool fixed, muted;
  bool get silent => muted || index == 0;
  double get value => silent ? 0.0 : (index - low) / (high - low);
  List<Object> get wire => [index, low, high, route, fixed, muted];
  bool sameDevice(MediaLevel other) => route == other.route &&
      low == other.low && high == other.high && fixed == other.fixed;
  bool matches(MediaLevel? other) => other != null && sameDevice(other) &&
      index == other.index && muted == other.muted;
  int indexOf(double v) => low + (v.clamp(0.0, 1.0) * (high - low)).round();

  // Reduce the player gain before raising the device volume, never vice versa.
  static ({double target, bool reducePlayerFirst})? handoff(
      MediaLevel? base, double previous, double gain) {
    if (base == null || !previous.isFinite || previous < 0 ||
        !gain.isFinite || gain <= 0) return null;
    return (target: (base.value * previous / gain).clamp(0.0, 1.0).toDouble(),
        reducePlayerFirst: previous > gain);
  }

  static MediaLevel? parse(Object? raw) {
    if (raw case [int index, int low, int high, String id, bool fixed, bool muted]) {
      if (low >= 0 && low < high && ((index >= low && index <= high) || (muted && index == 0)) && id.isNotEmpty) {
        return MediaLevel(index, low, high, id, fixed, muted);
      }
    }
    return null;
  }
}

/// One native observer for the foreground player stack. Keep only the newest
/// pending drag request; a new owner, route or lifecycle cancels it.
final class PixelVolume with WidgetsBindingObserver {
  PixelVolume();
  static final shared = PixelVolume();
  static const _channel = MethodChannel('PiliPixel/mediaVolume');
  final _owners = <Object, ValueChanged<double>>{};
  MediaLevel? _level;
  int _epoch = 0;
  bool _busy = false;
  double? _next;
  Timer? _settle;
  bool _foreground = false;
  bool _blocked = false;
  bool _touch = false;
  int? _reading;
  bool get silent => _level?.silent ?? false;

  void beginTouch() {
    _touch = true;
    _blocked = false;
    if (_active && !_busy) unawaited(refresh());
  }

  void endTouch() {
    _touch = false;
    _blocked = false;
  }

  void _interrupt(MediaLevel? next) {
    if (_touch) _blocked = true;
    cancelDrag();
    _show(next);
    if (next == null) unawaited(refresh());
  }

  void reconcile(MediaLevel? actual) {
    cancelDrag();
    _show(actual);
  }
  bool get _active => _owners.isNotEmpty && _foreground;

  static Future<MediaLevel?> _call(String method, [Object? args]) async {
    try {
      return MediaLevel.parse(await _channel.invokeMethod<Object?>(method, args));
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<MediaLevel?> read() => _call('read');
  static Future<MediaLevel?> write(MediaLevel base, double value) async {
    if (!value.isFinite || base.fixed) return base;
    return _call('write', {'route': base.route, 'seen': base.wire, 'value': value.clamp(0.0, 1.0)});
  }

  void cancelDrag() {
    _epoch++;
    _next = null;
    _settle?.cancel();
    _settle = null;
  }

  void _show(MediaLevel? level) {
    if (!_active) return;
    _level = level;
    if (level != null) _owners.values.last(level.value);
  }

  Future<void> refresh() async {
    if (!_active || _reading == _epoch) return;
    final token = _epoch;
    _reading = token;
    final level = await read();
    if (_reading == token) _reading = null;
    if (token != _epoch || !_active) return;
    if (_touch && _level != null && !_level!.matches(level)) {
      _blocked = true;
      cancelDrag();
    }
    _show(level);
  }

  Future<void> _event(MethodCall call) async {
    if (!_active) return;
    if (call.method == 'interrupt') {
      _interrupt(null);
      return;
    }
    if (call.method != 'state' && call.method != 'external') return;
    final changed = MediaLevel.parse(call.arguments);
    // Native writes cache their readback and do not publish a second echo.
    // A different snapshot invalidates both queued and in-flight results.
    if (call.method == 'external' || changed == null || !changed.matches(_level)) {
      _interrupt(changed);
    } else if (!_busy && _settle == null) {
      _show(changed);
    }
  }

  void attach(Object owner, ValueChanged<double> onLevel) {
    if (_owners.isEmpty) {
      WidgetsBinding.instance.addObserver(this);
      _foreground = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      _channel.setMethodCallHandler(_event);
      unawaited(_call('watch', true));
    }
    cancelDrag();
    _level = null;
    endTouch();
    _owners.remove(owner);
    _owners[owner] = onLevel;
    unawaited(refresh());
  }

  void detach(Object owner) {
    if (!_owners.containsKey(owner)) return;
    final current = identical(_owners.keys.last, owner);
    _owners.remove(owner);
    if (!current) return;
    endTouch();
    cancelDrag();
    _level = null;
    if (_owners.isEmpty) {
      WidgetsBinding.instance.removeObserver(this);
      _channel.setMethodCallHandler(null);
      unawaited(_call('watch', false));
    } else {
      unawaited(refresh());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    cancelDrag();
    if (_touch) _blocked = true;
    _foreground = state == AppLifecycleState.resumed;
    _level = null;
    if (_active) {
      unawaited(_call('watch', true));
      unawaited(refresh());
    }
  }

  bool request(double value) {
    if (!_active || _blocked || !value.isFinite) return false;
    final base = _level;
    if (base == null || base.fixed) {
      if (base == null) unawaited(refresh());
      return false;
    }
    _next = value.clamp(0.0, 1.0).toDouble();
    _settle?.cancel();
    _settle = null;
    if (!_busy) unawaited(_drain());
    return true;
  }

  Future<void> _drain() async {
    _busy = true;
    final token = ++_epoch;
    try {
      while (_active && _next != null && _level != null) {
        final base = _level!;
        final value = _next!;
        _next = null;
        if (base.indexOf(value) == base.index && !base.muted) break;
        final actual = await write(base, value);
        if (token != _epoch) return;
        if (actual == null || !actual.sameDevice(base) || actual.fixed ||
            actual.index != base.indexOf(value) || (actual.muted && value > 0)) {
          _interrupt(actual);
          break;
        }
        _level = actual;
      }
    } finally {
      final pending = _active && _next != null && _level != null;
      _busy = pending;
      if (pending) {
        unawaited(_drain());
      } else if (_active && token == _epoch) {
        // Preserve sub-step gesture deltas. Never persist or replay a target.
        _settle = Timer(const Duration(milliseconds: 110), () {
          _settle = null;
          unawaited(refresh());
        });
      }
    }
  }
}
