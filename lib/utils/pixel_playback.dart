import 'dart:async';

/// One idle engine, never a media URL, controller or audio session.
/// The ticket changes when ownership passes to the player or the slot is cleared.
final class EngineSlot<T extends Object> {
  EngineSlot(this.release, {this.lifetime = const Duration(seconds: 20)});

  final Future<void> Function(T) release;
  final Duration lifetime;
  T? _ready;
  Future<void>? _pending;
  int _ticket = 0;
  Timer? _expiry;
  Object? _config;

  bool get busy => _pending != null || _ready != null;
  bool get ready => _ready != null;

  Future<void> prepare(
    Object config,
    Future<bool> Function() allowed,
    Future<T> Function() create,
  ) {
    if (busy) return _pending ?? Future<void>.value();
    final ticket = ++_ticket;
    _config = config;
    _expiry = Timer(lifetime, clear);
    return _pending = _prepare(ticket, allowed, create);
  }

  Future<void> _prepare(int ticket, Future<bool> Function() allowed,
      Future<T> Function() create) async {
    T? result;
    try {
      if (!await Future.sync(allowed) || ticket != _ticket) return;
      result = await create();
      if (ticket != _ticket || !await allowed() || ticket != _ticket) return;
      _ready = result;
      result = null;
    } catch (_) {
      // Warming is optional. The regular player can still create its own engine.
    } finally {
      if (ticket == _ticket) {
        _pending = null;
        if (_ready == null) clear();
      }
      if (result != null) await _release(result);
    }
  }

  Future<void> _release(T value) async {
    try {
      await release(value);
    } catch (_) {
      // An abandoned engine must never block a user request.
    }
  }

  Future<T?> take(Object config, {Duration budget = const Duration(milliseconds: 60)}) async {
    if (_config != config) {
      clear();
      return null;
    }
    final ticket = _ticket;
    final pending = _pending;
    if (pending != null) {
      await pending.timeout(budget, onTimeout: () {});
    }
    if (ticket != _ticket) return null;
    final result = _ready;
    _ready = null;
    clear();
    return result;
  }

  void clear() {
    _ticket++;
    _expiry?.cancel();
    _expiry = null;
    _pending = null;
    _config = null;
    final engine = _ready;
    _ready = null;
    if (engine != null) unawaited(_release(engine));
  }
}

/// A first-frame notification belongs to a video output, not to each URL.
/// mpv playback-restart is tracked separately when a surface is reused.
final class PixelPlayback {
  PixelPlayback(this.start, {required this.reused, this.addressMs});
  final int start;
  final bool reused;
  final int? addressMs;
  bool warmed = false;
  int? engineMs, outputMs, openMs, surfaceMs, paramsMs, restartMs, frameMs;
  int? _openAt, _surfaceAt, _bufferAt;
  int _bufferMs = 0;
  bool _observedBuffer = false;
  final _settled = Completer<void>();

  int? get bufferMs => _observedBuffer && _settled.isCompleted ? _bufferMs : null;
  bool get settled => _settled.isCompleted;
  Future<void> get ready => _settled.future;
  int? get renderMs => paramsMs != null && frameMs != null && frameMs! >= paramsMs!
      ? frameMs! - paramsMs! : null;

  void opening(int now) => _openAt = now;
  void opened(int now) {
    if (_openAt != null) openMs = now - _openAt!;
  }

  void surfaceStart(int now) {
    if (!settled && _openAt != null) _surfaceAt ??= now;
  }

  void surfaceEnd(int now) {
    if (_surfaceAt != null && !settled) surfaceMs ??= now - _surfaceAt!;
  }

  void parameters(int now) {
    if (surfaceMs != null && !settled) paramsMs ??= now - start;
  }

  void buffering(bool active, int now) {
    if (_openAt == null || settled) return;
    if (active) {
      _observedBuffer = true;
      _bufferAt ??= now;
    } else if (_bufferAt != null) {
      _bufferMs += now - _bufferAt!;
      _bufferAt = null;
    }
  }

  void restart(int now) {
    if (surfaceMs == null || restartMs != null || (settled && frameMs == null)) return;
    if (frameMs != null && now - start - frameMs! > 500) return;
    restartMs = now - start;
    if (reused) finish(now);
  }

  void frame(int now) {
    if (reused || settled) return;
    frameMs = now - start;
    finish(now);
  }

  void finish(int now) {
    if (settled) return;
    buffering(false, now);
    _settled.complete();
  }
}
