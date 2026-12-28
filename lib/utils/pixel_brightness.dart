import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// One object per route. It survives player widget rebuilds, but not a pop.
final class PixelBrightness with WidgetsBindingObserver {
  static const _channel = MethodChannel('PiliPixel/windowBrightness');
  static PixelBrightness? _current;
  static int _next = 0;
  static PixelBrightness? get current => _current;

  int _id = 0;
  int? _frame;
  double? _target;
  double _delta = 0;
  bool _busy = false;
  bool _needsClaim = false;
  ValueChanged<double>? _indicator;

  static double adjust(double base, double delta) {
    // Constant travel on the square-root scale gives smaller steps near black.
    final axis = (math.sqrt(base.clamp(0.0, 1.0)) + delta).clamp(0.0, 1.0).toDouble();
    return math.max(.01, axis * axis);
  }

  static Future<T?> _call<T>(String method, int id, [double? level]) async {
    try {
      return await _channel.invokeMethod<T>(method, {
        'id': id, 'level': ?level,
      }).timeout(const Duration(milliseconds: 400));
    } catch (_) {
      return null;
    }
  }

  void show() {
    if (_current == this) return;
    _current?.hide();
    _current = this;
    WidgetsBinding.instance.addObserver(this);
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) _start();
  }

  void hide() {
    if (_current != this) return;
    _current = null;
    WidgetsBinding.instance.removeObserver(this);
    _stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_current != this) return;
    if (state == AppLifecycleState.resumed) {
      _start();
    } else {
      _stop();
    }
  }

  void _start() {
    if (_id != 0) return;
    final id = _id = ++_next;
    // This runs independently of player initialization. MethodChannel is FIFO.
    _needsClaim = false;
    // Enqueue both before returning so a following inspect or drag cannot
    // overtake restoration. Android checks the same id on every write.
    unawaited(_send('claim', id));
    if (_target != null) unawaited(_send('write', id, _target));
  }

  Future<void> _send(String method, int id, [double? value]) async {
    final ok = await _call<bool>(method, id, value);
    if (id == _id && ok != true) _needsClaim = true;
  }

  void _stop() {
    final id = _id;
    _id = 0;
    if (_frame != null) SchedulerBinding.instance.cancelFrameCallbackWithId(_frame!);
    _frame = null;
    _busy = false;
    _delta = 0;
    _indicator = null;
    if (id != 0) unawaited(_call<void>('release', id));
  }

  int get generation => _id;

  void drag(int generation, double delta, ValueChanged<double> indicator) {
    if (_id == 0 || generation != _id || _current != this ||
        !delta.isFinite || delta == 0) return;
    _delta += delta;
    _indicator = indicator;
    _schedule();
  }

  void _schedule() {
    if (_busy || _frame != null || _delta == 0 || _id == 0) return;
    final id = _id;
    _frame = SchedulerBinding.instance.scheduleFrameCallback((_) {
      _frame = null;
      if (_id == id) unawaited(_flush(id));
    });
  }

  Future<void> _flush(int id) async {
    _busy = true;
    try {
      // A pause/resume race may have rejected the claim. Retry only on input.
      if (_needsClaim) {
        final ok = await _call<bool>('claim', id);
        if (id != _id) return;
        if (ok != true) {
          _delta = 0;
          return;
        }
        _needsClaim = false;
      }
      final base = _target ?? await _call<double>('read', id);
      if (id != _id) return;
      if (base == null || !base.isFinite || base < 0 || base > 1 || _delta == 0) {
        if (base == null) _needsClaim = true;
        _delta = 0;
        return;
      }
      final next = adjust(base, _delta);
      _delta = 0;
      if (await _call<bool>('write', id, next) == true && id == _id) {
        _target = next;
        _indicator?.call(next);
      } else if (id == _id) {
        _needsClaim = true;
      }
    } finally {
      if (id == _id) {
        _busy = false;
        if (_delta == 0) _indicator = null;
        _schedule();
      }
    }
  }

  static Future<double?> inspectWindow() => _call<double>('inspect', 0);
}
