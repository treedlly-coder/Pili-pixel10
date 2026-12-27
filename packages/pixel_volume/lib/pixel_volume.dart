import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

final class MediaLevel {
  const MediaLevel(this.index, this.low, this.high, this.route, this.fixed);
  final int index, low, high;
  final String route;
  final bool fixed;
  double get value => (index - low) / (high - low);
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
    if (raw case [int index, int low, int high, String id, bool fixed]) {
      if (low >= 0 && low < high && index >= low && index <= high && id.isNotEmpty) {
        return MediaLevel(index, low, high, id, fixed);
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
  bool _foreground = true;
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
    if (!value.isFinite() || base.fixed) return base;
    return _call('write', {'route': base.route, 'value': value.clamp(0.0, 1.0)});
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
    if (!_active) return;
    final token = _epoch;
    final level = await read();
    if (token == _epoch && _active) _show(level);
  }

  Future<void> _event(MethodCall call) async {
    if (!_active || call.method != 'state') return;
    final changed = MediaLevel.parse(call.arguments);
    if (changed == null || changed.route != _level?.route) {
      cancelDrag();
      _show(changed);
      if (changed == null) unawaited(refresh());
    } else if (!_busy && _settle == null) {
      _show(changed);
    }
    // During a drag the trailing read includes hardware-key and headset changes.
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
    _owners.remove(owner);
    _owners[owner] = onLevel;
    unawaited(refresh());
  }

  void detach(Object owner) {
    if (!_owners.containsKey(owner)) return;
    final current = identical(_owners.keys.last, owner);
    _owners.remove(owner);
    if (!current) return;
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
    _foreground = state == AppLifecycleState.resumed;
    _level = null;
    if (_active) {
      unawaited(_call('watch', true));
      unawaited(refresh());
    }
  }

  void request(double value) {
    if (!_active || !value.isFinite) return;
    final base = _level;
    if (base == null || base.fixed) {
      unawaited(refresh());
      return;
    }
    _next = value.clamp(0.0, 1.0).toDouble();
    _settle?.cancel();
    _settle = null;
    if (!_busy) unawaited(_drain());
  }

  Future<void> _drain() async {
    _busy = true;
    final token = ++_epoch;
    try {
      while (_active && _next != null && _level != null) {
        final base = _level!;
        final value = _next!;
        _next = null;
        if (base.indexOf(value) == base.index) break;
        final actual = await write(base, value);
        if (token != _epoch) return;
        _level = actual;
        if (actual == null || actual.route != base.route || actual.fixed) {
          _next = null;
          _show(actual);
          break;
        }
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
