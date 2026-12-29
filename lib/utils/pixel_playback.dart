import 'dart:async';

/// The user's explicit play can start a continuous session with entry
/// autoplay disabled. Selecting an episode alone never grants mobile playback.
final class EpisodePlayback {
  bool _manualSession = false;

  void tappedPlay() => _manualSession = true;

  // Choosing a cover with autoplay off is not a playback attempt.
  bool wantsPlayback({required bool enabled}) => enabled || _manualSession;

  bool allow({required bool enabled, required bool wifiOnly, required bool? wifi}) {
    if (wifiOnly && wifi != true) {
      _manualSession = false;
      return false;
    }
    return wantsPlayback(enabled: enabled);
  }
}

/// Allocate only when a listener changes, not on every position update.
/// Removed callbacks stay silent even when an earlier listener closed a page.
final class PlaybackListeners<T> {
  Set<void Function(T)> _active = {};

  void add(void Function(T) listener) {
    if (!_active.contains(listener)) _active = {..._active, listener};
  }

  void remove(void Function(T) listener) {
    if (_active.contains(listener)) _active = {..._active}..remove(listener);
  }

  void clear() => _active = {};

  void emit(T event) {
    final snapshot = _active;
    for (final listener in snapshot) {
      if (identical(_active, snapshot) || _active.contains(listener)) listener(event);
    }
  }
}

/// One idle engine, never a media URL, controller or audio session.
/// The ticket changes when ownership passes to the player or the slot is cleared.
final class EngineSlot<T extends Object> {
  EngineSlot(this.release, {this.lifetime = const Duration(seconds: 20)});

  final Future<void> Function(T) release;
  final Duration lifetime;
  T? _ready;
  Future<void>? _pending;
  int _ticket = 0;
  int? _creating;
  Completer<void>? _cancel;
  Timer? _expiry;
  Object? _config;
  String status = '未预热';
  int? creationMs;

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
    _cancel = Completer<void>();
    status = '准备中';
    creationMs = null;
    _expiry = Timer(lifetime, () => clear('已过期'));
    return _pending = _prepare(ticket, allowed, create);
  }

  Future<void> _prepare(int ticket, Future<bool> Function() allowed,
      Future<T> Function() create) async {
    T? result;
    var reason = '系统限制';
    try {
      if (!await Future.sync(allowed) || ticket != _ticket) return;
      final clock = Stopwatch()..start();
      _creating = ticket;
      result = await create();
      if (ticket != _ticket) return;
      creationMs = clock.elapsedMilliseconds;
      if (!await allowed() || ticket != _ticket) return;
      status = '已就绪';
      _ready = result;
      result = null;
    } catch (_) {
      reason = '初始化失败';
    } finally {
      if (ticket == _ticket) {
        _pending = null;
        if (_ready == null) clear(reason);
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
    if (!busy) {
      if (status == '已命中') clear('未预热');
      return null;
    }
    if (_config != config) {
      clear('配置变更');
      return null;
    }
    final ticket = _ticket;
    final pending = _pending;
    if (pending != null) {
      final joined = Future.any<void>([pending, _cancel!.future]);
      await joined.timeout(budget, onTimeout: () {});
      // Only a native create already in flight gets a bounded grace period.
      // Never extend a wait for permission, or survive background invalidation.
      if (_creating == ticket && identical(_pending, pending)) {
        await joined.timeout(const Duration(milliseconds: 160), onTimeout: () {});
      }
    }
    if (ticket != _ticket) return null;
    final result = _ready;
    _ready = null;
    clear(result == null ? '等待超时' : '已命中');
    return result;
  }

  void clear([String reason = '已释放']) {
    status = reason;
    if (reason != '已命中') creationMs = null;
    _ticket++;
    _creating = null;
    _cancel?.complete();
    _cancel = null;
    _expiry?.cancel();
    _expiry = null;
    _pending = null;
    _config = null;
    final engine = _ready;
    _ready = null;
    if (engine != null) unawaited(_release(engine));
  }
}

/// A one-shot match for a delayed tap. Never include user dwell time.
final class PendingAddress {
  int? _ms, _revision, _cid;
  void reset() { _ms = _revision = _cid = null; }
  void save(int revision, int cid, int ms) {
    _revision = revision;
    _cid = cid;
    _ms = ms;
  }
  int? take(int revision, int cid) {
    final value = _revision == revision && _cid == cid ? _ms : null;
    reset();
    return value;
  }
}

enum PlayEntry {
  automatic('自动点播'), manual('手动播放'), quality('画质或音轨切换'),
  fullscreen('全屏升档'), recovery('页面恢复'), other('直接打开');
  const PlayEntry(this.label);
  final String label;
}

enum PlayFeed { home, following }

/// Share only an outstanding pagelist request. No account data or stale
/// metadata is retained after it resolves. Navigation has a separate epoch.
final class FeedLookup<T> {
  final _active = <Object, Future<T>>{};
  final choices = SelectionEpoch();

  Future<T> resolve(Object key, Future<T> Function() load) =>
      _active.putIfAbsent(key, () => Future<T>.sync(load).whenComplete(() {
        _active.remove(key);
      }));
}

/// Metrics for successful openings only. No URLs, account data or native handles.
final class PlayHistory {
  final _rows = <({int ms, bool reuse, bool warm, bool expanded,
      PlayFeed? feed, int? tapMs, bool retry})>[];
  int get length => _rows.length;
  void add(PixelPlayback trace) {
    final time = trace.reused ? trace.restartMs : trace.frameMs;
    if (trace._recorded || time == null || time < 0) return;
    trace._recorded = true;
    if (_rows.length == 20) _rows.removeAt(0);
    _rows.add((ms: time, reuse: trace.reused, warm: trace.warmed,
        expanded: trace.expanded, feed: trace.attempt?.feed,
        tapMs: trace.entry == PlayEntry.manual ? trace.tapToReadyMs : null,
        retry: trace.retries > 0));
  }
  String get report {
    if (_rows.isEmpty) return '最近点播　暂无就绪样本';
    String line(bool reuse) {
      final sorted = [for (final row in _rows) if (row.reuse == reuse) row.ms]..sort();
      final n = sorted.length;
      if (n == 0) return '—';
      int at(int p) => sorted[(n * p + 99) ~/ 100 - 1];
      final p95 = n < 10 ? '样本不足' : '${at(95)} ms';
      return '$n 次 · ${at(50)} ms / $p95';
    }
    String feedLine(PlayFeed source) {
      final rows = _rows.where((r) => r.feed == source && r.tapMs != null);
      final times = rows.map((r) => r.tapMs!).toList()..sort();
      if (times.isEmpty) return '—';
      final middle = times.length ~/ 2;
      final median = ((times[middle] + times[(times.length - 1) ~/ 2]) / 2).round();
      return '$median ms（${times.length} 次，重试 ${rows.where((r) => r.retry).length} 次）';
    }
    final fresh = _rows.where((row) => !row.reuse);
    final hits = fresh.where((row) => row.warm).length;
    final expanded = _rows.where((row) => row.expanded).length;
    return '最近 $length 次就绪 · 设置片源起算 P50 / P95\n'
        '新建首帧　${line(false)}\n复用就绪　${line(true)}\n'
        '新建命中预热 $hits/${fresh.length}　自动扩容 $expanded/$length\n'
        '手动点击到就绪 P50　首页 ${feedLine(PlayFeed.home)}\n'
        '关注 ${feedLine(PlayFeed.following)}';
  }
}

/// Share in-flight lookups and retain only successful results. A late error
/// from a previous account or episode must not evict a newer request.
final class RetryableRequest<T> {
  Future<T>? _active;
  void clear() => _active = null;

  Future<T> getOrStart(Future<T> Function() start, bool Function(T) keep) {
    final existing = _active;
    if (existing != null) return existing;
    late final Future<T> request;
    request = Future<T>.sync(start).then((value) {
      if (identical(_active, request) && !keep(value)) clear();
      return value;
    }, onError: (Object error, StackTrace stack) {
      if (identical(_active, request)) clear();
      Error.throwWithStackTrace(error, stack);
    });
    return _active = request;
  }
}

/// One URL query. Never carry timing or Wi-Fi assumptions across manual
/// quality changes, language changes, or a delayed press of Play.
typedef VodRequest = ({int start, int? addressMs});

/// The MPV byte budget limits read-ahead, it is not a pre-play threshold.
/// Target six real seconds for high bitrate video. Never expand the backward
/// cache, user overrides, cellular, live or local playback.
abstract final class VodBuffer {
  static const mib = 1024 * 1024;

  // Only eligible sources incur a platform check. Never depend on a URL
  // timing sample, which does not exist for quality changes and retries.
  static Future<int?> confirm(int? candidate, Future<bool?> Function() check) async {
    if (candidate == null) return null;
    try {
      return await check().timeout(const Duration(milliseconds: 250)) == true
          ? candidate : null;
    } catch (_) {
      return null;
    }
  }

  static String defaultReason(String source, int? bits, double speed) {
    if (bits == null || bits <= 0 || bits > 100000000) return '码率不可用';
    if (!speed.isFinite || speed <= 0 || speed > 8) return '倍速异常';
    final uri = Uri.tryParse(source);
    if (uri == null || uri.host.isEmpty || uri.scheme != 'https' ||
        !uri.path.toLowerCase().endsWith('.m4s')) return '非直连 HTTPS m4s';
    return '4 MiB 已满足估算';
  }

  static int? forwardBytes({
    required bool wifi,
    required bool custom,
    required bool live,
    required String source,
    required int? bitsPerSecond,
    required double speed,
  }) {
    if (live || custom || !wifi || bitsPerSecond == null || bitsPerSecond <= 0 ||
        bitsPerSecond > 100000000 || !speed.isFinite || speed <= 0 || speed > 8) {
      return null;
    }
    final uri = Uri.tryParse(source);
    if (uri == null || uri.host.isEmpty || uri.scheme != 'https' ||
        !uri.path.toLowerCase().endsWith('.m4s')) return null;
    final needed = (bitsPerSecond * speed * 6 / (8 * mib)).ceil();
    if (needed <= 4) return null;
    return (needed > 8 ? 8 : needed) * mib;
  }
}

/// A first-frame notification belongs to a video output, not to each URL.
/// mpv playback-restart is tracked separately when a surface is reused.
final class PixelPlayback {
  PixelPlayback(this.start, {required this.reused, this.addressMs, this.requestStart});
  final int start;
  final bool reused;
  PlayAttempt? attempt;
  final int? addressMs;
  final int? requestStart;
  int? forwardBytes;
  int? get requestToReadyMs {
    final request = requestStart;
    final readyAt = reused ? restartMs : frameMs;
    if (request == null || request > start || readyAt == null) return null;
    return start - request + readyAt;
  }

  bool _recorded = false;
  bool expanded = false;
  PlayEntry entry = PlayEntry.other;
  int? tapAt, bits, videoWidth, videoHeight;
  double? speed, fps;
  int retries = 0;
  String? audioCodec;
  String get dimensions {
    final w = videoWidth, h = videoHeight, rate = fps;
    final size = w == null || h == null ? '—' : '$w×$h';
    return rate == null ? size : '$size · ${rate.toStringAsFixed(2)} fps';
  }
  int? get tapToReadyMs {
    final tap = tapAt;
    final ready = _readyAt;
    return tap == null || tap > start || ready == null ? null : start - tap + ready;
  }
  String? bufferPolicy;
  int? get _readyAt => reused ? restartMs : frameMs;
  int? get cacheDeadline => _readyAt == null ? null : start + _readyAt! + 10000;
  int? _pauseAt;
  int _pauses = 0, _pausedMs = 0;
  bool _observed = false, _closed = false, _failed = false;
  int? _ended;
  int? get cachePauses => _closed && _observed && !_failed ? _pauses : null;
  int? get cacheDurationMs => cachePauses == null ? null : _pausedMs;
  String get cacheSummary {
    if (_failed) return '不可用';
    if (!_closed) return _observed ? '采集中' : '—';
    if (!_observed) return '不可用';
    final label = _ended == cacheDeadline ? '已完成' : '提前结束';
    return '$label · $_pauses 次 / $_pausedMs ms';
  }

  bool observeCache(int now) {
    final end = cacheDeadline;
    return !_closed && end != null && now >= end - 10000 && now < end;
  }

  void cacheState(bool? paused, int now) {
    if (!observeCache(now)) return;
    if (paused == null) {
      _failed = _closed = true;
      return;
    }
    _observed = true;
    if (paused && _pauseAt == null) {
      _pauses++;
      _pauseAt = now;
    } else if (!paused && _pauseAt != null) {
      _pausedMs += now - _pauseAt!;
      _pauseAt = null;
    }
  }

  void closeCache(int now) {
    final end = cacheDeadline;
    if (_closed || end == null) return;
    final stop = now > end ? end : now;
    _ended = stop;
    _closed = true;
    if (_pauseAt != null) _pausedMs += stop - _pauseAt!;
  }

  bool warmed = false;
  String warmStatus = '未预热';
  int? warmMs;
  int? engineMs, outputMs, openMs, surfaceMs, paramsMs, restartMs, frameMs;
  int? _openAt, _surfaceAt, _bufferAt;
  int? bufferStartMs, lateParamsMs;
  int? get openStartMs => _openAt == null ? null : _openAt! - start;
  String get parameterTime {
    if (paramsMs != null) return '$paramsMs ms';
    if (lateParamsMs != null) return '$lateParamsMs ms（首帧后）';
    return '未观测';
  }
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
    // A new output may publish dimensions while the surface is attaching.
    // With reused output, wait for this source's surface to exclude stale data.
    if (_openAt == null || (reused && surfaceMs == null)) return;
    if (settled) {
      // A delayed format event is not a timestamp for decoding the first frame.
      final first = frameMs;
      if (first != null && paramsMs == null && now - start - first <= 500) {
        lateParamsMs ??= now - start;
      }
      return;
    }
    paramsMs ??= now - start;
  }

  void buffering(bool active, int now) {
    if (_openAt == null || settled) return;
    if (active) {
      bufferStartMs ??= now - start;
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

/// Reserve before any async episode resolution. A failed newer choice still wins.
final class SelectionEpoch {
  int _epoch = 0;
  int reserve() => ++_epoch;
  bool accepts(int token) => token == _epoch;
}

final _tlsFailure = RegExp(r'\b(?:(?:tls|ssl)(?: connection)? (?:handshake (?:failed|failure|error)|'
    r'connect error|connection failed|certificate verify failed|error)|'
    r'ssl_connect failed|certificate (?:verify|verification) failed)\b');

/// Only retain fixed categories. An mpv error can contain a signed media URL.
String playerErrorKind(String message) {
  final s = message.toLowerCase().replaceAll(RegExp(r'https?://\S+'), '');
  for (final code in ['401','403','404','410','412','416','429','500','502','503','504']) {
    if (s.contains('http error $code') || s.contains('http $code') ||
        s.contains('status code $code') || s.contains('$code forbidden') ||
        s.contains('$code not found')) return 'HTTP $code';
  }
  if (s.contains('timed out') || s.contains('timeout')) return '连接超时';
  if (_tlsFailure.hasMatch(s)) return 'TLS';
  if (s.contains('resolve') || s.contains('getaddrinfo') ||
      s.contains('name or service not known')) return 'DNS';
  if (s.contains('connection') || s.contains('network') || s.contains('tcp:')) return '连接失败';
  if (s.contains('mediacodec') || s.contains('hwdec')) return '硬件解码';
  if (s.contains('decoder') || s.contains('codec')) return '编解码';
  if (s.contains('surface') || s.contains('video output')) return '画面输出';
  if (s.contains('audiotrack') || s.contains('audio output')) return '音频输出';
  if (s.contains('invalid data') || s.contains('demux')) return '媒体解析';
  if (s.contains('failed to open') || s.contains('cannot open') ||
      s.contains('can not open') || s.contains('error opening')) return '媒体打开失败';
  if (s.contains('edl://')) return '分轨输入';
  return '其他播放器错误';
}

/// Opening at a saved position is not proof of playback. A single nonzero
/// sample may just be mpv landing on the requested timestamp.
final class StartupMotion {
  StartupMotion(this.target);
  final Duration target;
  int? _first;
  int? observed;
  bool moved = false;

  bool note(Duration? value) {
    if (moved || value == null || value <= Duration.zero) return moved;
    final ms = value.inMilliseconds;
    observed = ms;
    // A short initial sample followed by a jump to the requested start
    // is still a single landing. Measure progress beyond that point.
    if (ms < target.inMilliseconds) return false;
    final baseline = _first;
    if (baseline == null || ms < baseline) {
      _first = ms;
    } else if (ms - baseline >= 250) {
      moved = true;
    }
    return moved;
  }
}

/// Keep the last attempted open separate from the last ready-frame sample.
final class OpenReport {
  OpenReport(this.entry, this.startMs, this.split, this.hasBackup);
  final PlayEntry entry;
  final int startMs;
  final bool split, hasBackup;
  int? observed;
  int reopens = 0;
  String route = '主线路';
  String? primaryError, retryError;
  int? triggerMs;
  String trigger = '—';
  String get recovery => triggerMs == null ? '—' : '$trigger · $triggerMs ms';
  bool advanced = false;
  int lookups = 0;
  String refresh = '未请求';
  String? noBackup;
  String change = '—';

  bool changing = false;
  String? handoffError;
  int? probeMs;
  int deferredChecks = 0;
  String? trackHint;
  String? selection;
  int manualRetries = 0;
  bool _videoFailed = false, _audioFailed = false;
  String? get failedTrack => _videoFailed ? (_audioFailed ? '双轨' : '视频')
      : _audioFailed ? '音频' : null;

  // Only the active pair can guide the next retry. Preserve initial timestamps.
  void resetTrackErrors() {
    _videoFailed = _audioFailed = false;
  }
  int? firstErrorMs, videoErrorMs, audioErrorMs, firstGrowthMs, movedMs;
  String _stamp(int? ms) => ms == null ? '—' : '$ms ms';
  void error(String message, {String? video, String? audio, int? elapsedMs}) {
    final kind = playerErrorKind(message);
    if (changing) {
      handoffError ??= kind;
      return;
    }
    if (reopens == 0) firstErrorMs ??= elapsedMs;
    // mpv may emit the status code and the exact failed URL on separate
    // lines. Never infer a track from a bare status, a host or an EDL.
    if (split && !message.contains('edl://') &&
        (StartupWindow.networkError(message) || StartupWindow.mediaOpenError(message) ||
         message.trimLeft().toLowerCase().startsWith('error opening input file '))) {
      final links = RegExp(r'https?://\S+').allMatches(message).map((m) => m[0]!).toSet();
      if (links.length == 1 && video != audio) {
        final link = links.single;
        bool matches(String? address) => address != null &&
            (link == address || (link == '$address.' && link != video && link != audio));
        final badVideo = matches(video), badAudio = matches(audio);
        if (badVideo != badAudio) {
          _videoFailed |= badVideo;
          _audioFailed |= badAudio;
          if (reopens == 0) {
            if (badVideo) videoErrorMs ??= elapsedMs;
            if (badAudio) audioErrorMs ??= elapsedMs;
            trackHint ??= failedTrack;
          }
        }
      }
    }
    final old = reopens == 0 ? primaryError : retryError;
    if (old != null && old != '其他播放器错误' && old != '媒体打开失败' &&
        old != '分轨输入') return;
    if (old != null && kind == '其他播放器错误') return;
    if (reopens == 0) {
      primaryError = kind;
    } else {
      retryError = kind;
    }
  }

  String get summary => '本次打开 ${entry.label}　${split ? "分轨" : "单流"}　起点 $startMs ms　'
      '有备用 ${hasBackup ? "是" : "否"}\n'
      '起播位置采样 ${observed == null ? "—" : "$observed ms"}　连续推进 ${advanced ? "是" : "否"}　'
      '重新打开 $reopens 次　$route\n'
      '首次线路错误 ${primaryError ?? "—"}　重试线路错误 ${retryError ?? "—"}'
      '　交接期 ${handoffError ?? "—"}　首次网络报错关联 ${trackHint ?? "未定位"}\n'
      '备用状态 ${noBackup ?? (hasBackup ? "可用" : "无候选")}　起播重新取址 $lookups 次　$refresh'
      '${probeMs == null ? "" : "　提前请求 $probeMs ms"}\n'
      '最近取址变化 $change　自动恢复触发 $recovery'
      '${selection == null ? "" : "　$selection"}'
      '${deferredChecks == 0 ? "" : "　起播检查因失焦延后 $deferredChecks 次"}'
      '　首次打开起算　首错 ${_stamp(firstErrorMs)}　视频 ${_stamp(videoErrorMs)}'
      '　音频 ${_stamp(audioErrorMs)}　缓冲增长 ${_stamp(firstGrowthMs)}　推进 ${_stamp(movedMs)}';
}

enum PlayOutcome { ready, failed, unavailable, replaced, abandoned, blocked, timeout }

final class PlayAttempt {
  PlayAttempt(this.start, this.switching);
  final int start;
  final bool switching;
  PlayFeed? feed;
  int? cardToPageMs, cidMs, addressReadyMs;
  // This row is already bounded by AttemptBook. Store only fixed categories
  // and numbers, never a player, stream URL, exception or account identifier.
  String? failureDetail;
  String? recoveryDetail;
  void recordFailure(String reason, OpenReport? report) {
    if (feed == null) return;
    String ms(int? value) => value == null ? '—' : '$value ms';
    failureDetail = '$reason　查址 ${ms(addressReadyMs)}'
        '　分集 ${embeddedCid == true ? "自带" : ms(cidMs)}'
        '${report == null ? "" : "\n${report.summary}"}';
    recoveryDetail = report == null || report.manualRetries == 0
        ? null : '手动重试 ${report.manualRetries} 次　仍未就绪';
  }
  bool? embeddedCid;
  PlayOutcome? result;
  int? elapsed, progressMs, supplementMs;
  bool prepared = false, renewed = false, initialized = false;
  int? validationMs;
  bool get canRenew => prepared && !renewed && result == null;
  bool claimRenewal() {
    if (!canRenew) return false;
    renewed = true;
    return true;
  }
  String link = '未知';
  String power = '—';
  Timer? _timer;

  void arm() {
    _timer = Timer(const Duration(seconds: 30), () => finish(PlayOutcome.timeout));
  }

  void finish(PlayOutcome value, [int? now]) {
    if (result != null) return;
    result = value;
    if (value == PlayOutcome.failed && failureDetail == null) {
      recordFailure('准备播放失败', null);
    }
    _timer?.cancel();
    if (now != null && now >= start) elapsed = now - start;
  }
}

final class AttemptBook {
  final _rows = <PlayAttempt>[];
  PlayAttempt add(int now, {bool switching = false}) {
    if (_rows.length == 40) _rows.removeAt(0);
    final row = PlayAttempt(now, switching);
    _rows.add(row);
    return row;
  }

  String get report {
    int count(PlayOutcome? outcome) => _rows.where((a) => a.result == outcome).length;
    final times = [for (final a in _rows)
      if (a.switching && a.result == PlayOutcome.ready && a.elapsed != null) a.elapsed!]
        ..sort();
    final n = times.length;
    final median = n == 0 ? '—' : '${((times[n ~/ 2] + times[(n - 1) ~/ 2]) / 2).round()} ms';
    final last = _rows.lastOrNull;
    String outcomes(PlayFeed source) {
      final rows = _rows.where((r) => r.feed == source);
      int n(PlayOutcome value) => rows.where((r) => r.result == value).length;
      return '就绪 ${n(PlayOutcome.ready)}/${rows.length}　失败 ${n(PlayOutcome.failed)}'
          '　超时 ${n(PlayOutcome.timeout)}　无流 ${n(PlayOutcome.unavailable)}';
    }
    String ms(int? t) => t == null ? '—' : '$t ms';
    String failure(PlayFeed feed, String label) {
      for (final row in _rows.reversed) {
        if (row.feed == feed && row.failureDetail != null) {
          return '\n最近${label}失败　${row.failureDetail}'
              '${row.recoveryDetail == null ? "" : "\n${row.recoveryDetail}"}';
        }
      }
      return '';
    }
    return '最近 ${_rows.length} 次起播　就绪 ${count(PlayOutcome.ready)}　失败 ${count(PlayOutcome.failed)}'
        '　无可用流 ${count(PlayOutcome.unavailable)}'
        '　超时 ${count(PlayOutcome.timeout)}　等待 ${count(null)}\n'
        '替换 ${count(PlayOutcome.replaced)}　离开 ${count(PlayOutcome.abandoned)}　网络拦截 ${count(PlayOutcome.blocked)}\n'
        '换集到就绪 P50 $median（$n 次）　最近 ${last?.link ?? '—'} ${last?.power ?? ''}\n'
        '进度额外等待 ${ms(last?.progressMs)}　补画质 ${ms(last?.supplementMs)}'
        '　预取命中 ${last?.prepared == true ? '是' : '否'}'
        '　复核 ${ms(last?.validationMs)}　预取失效重取 ${last?.renewed == true ? '是' : '否'}'
        '\n入口尝试（含离开与等待）　首页 ${outcomes(PlayFeed.home)}\n关注 ${outcomes(PlayFeed.following)}'
        '\n最近入口 ${switch (last?.feed) { PlayFeed.home => "首页", PlayFeed.following => "关注", _ => "其他" }}'
        '　卡片到详情 ${ms(last?.cardToPageMs)}　分集 ${last?.embeddedCid == true ? "自带" : ms(last?.cidMs)}'
        '　查址 ${ms(last?.addressReadyMs)}'
        '\n预初始化点击后开始播放 ${_rows.where((a) => a.initialized && a.result == PlayOutcome.ready).length} 次'
        '${failure(PlayFeed.following, "关注")}${failure(PlayFeed.home, "首页")}';
  }
}

/// Only used for speculative entries. Unknown formats fall back to a fresh query.
bool validMediaAddress(String value, int unixSeconds) {
  try {
    final url = Uri.tryParse(value);
    if (url == null || !url.isScheme('https') || url.host.isEmpty) return false;
    final raw = url.queryParameters['deadline'] ?? url.queryParameters['expires'];
    if (raw == null) return true; // the slot still enforces a local 35 s TTL
    final deadline = int.tryParse(raw);
    return deadline != null && deadline > unixSeconds + 30;
  } on FormatException {
    return false;
  }
}

String? _trackRejection(String url, int now) {
  final u = Uri.tryParse(url);
  if (u == null || !u.isScheme('https') || u.userInfo.isNotEmpty || u.hasFragment ||
      !const ['.bilivideo.com', '.bilivideo.cn', '.acgvideo.com', '.akamaized.net']
          .any(u.host.endsWith)) return '受限';
  return validMediaAddress(url, now) ? null : '时效';
}

bool _specialTrack(Uri uri) =>
    uri.host.contains('.mcdn.') || uri.queryParameters['os'] == 'mcdn';

// Only override the default when an intact, trusted address is available.
// Preserve the existing proxy handling of specialized mcdn resources.
String initialTrack(String selected, Iterable<String> urls, int now) {
  String? first;
  for (final url in urls) {
    if (_trackRejection(url, now) != null) continue;
    final uri = Uri.parse(url);
    if (_specialTrack(uri)) continue;
    if (url == selected) return selected;
    first ??= url;
  }
  if (first != null) return first;
  // A transformed special/proxy route can still be the only valid source.
  // Never revive a known expired address from the original response.
  return selected.startsWith('https://') && !validMediaAddress(selected, now)
      ? '' : selected;
}

String trackSummary(String active, Iterable<String> urls, int now) {
  final counts = <String, int>{};
  for (final url in urls) {
    final label = _trackRejection(url, now) ?? (url == active ? '相同' : '不同');
    counts[label] = (counts[label] ?? 0) + 1;
  }
  if (counts.isEmpty) return '无地址';
  return counts.entries.map((e) => '${e.key}${e.value}').join('/');
}

/// Choose an untouched, signed address for this exact representation.
/// Do not synthesize a host or transfer a token to another origin.
String alternateTrack(String selected, Iterable<String> urls, int now) {
  final host = Uri.tryParse(selected)?.host;
  String? sameHost;
  for (final url in urls) {
    if (url == selected || _trackRejection(url, now) != null) continue;
    final uri = Uri.parse(url);
    if (_specialTrack(uri)) continue;
    if (uri.host != host) return url;
    sameHost ??= url;
  }
  return sameHost ?? selected;
}

/// Only choose complete addresses from this fresh response. Prefer a new
/// host, then a re-signed address. Reconnect if the server returns one URL.
String? refreshedTrack(String previous, Iterable<String> candidates, int now) {
  final oldHost = Uri.tryParse(previous)?.host;
  String? changed, same;
  for (final url in candidates) {
    if (_trackRejection(url, now) != null) continue;
    final u = Uri.parse(url);
    if (_specialTrack(u)) continue;
    if (u.host != oldHost) return url;
    if (url == previous) {
      same = url;
    } else {
      changed ??= url;
    }
  }
  return changed ?? same;
}

/// Allow one re-evaluation after a seek, speed change or transient veto.
/// Measured in wall time so seeking cannot replenish a source's budget.
final class PredictionBudget {
  int _remaining = 2;
  int _after = 0;

  bool claim(int now) {
    if (_remaining == 0 || now < _after) return false;
    _remaining--;
    _after = now + 5000;
    return true;
  }
}

/// One consumable metadata response. Never wait for unfinished predictions.
final class NextSlot<T extends Object> {
  int _serial = 0, _expires = 0;
  Object? _key;
  T? _value;
  int begin(Object key, int now) {
    clear();
    _key = key;
    _expires = now + 35000;
    return _serial;
  }
  bool active(int ticket, int now) =>
      _key != null && ticket == _serial && now < _expires;
  bool put(int ticket, int now, T value) {
    if (!active(ticket, now)) return false;
    _value = value;
    return true;
  }
  T? take(Object key, int now) {
    final result = key == _key && now < _expires ? _value : null;
    clear();
    return result;
  }
  bool readyFor(Object key, int now) =>
      _value != null && key == _key && now < _expires;
  bool get busy => _key != null;
  void clear() {
    _serial++;
    _key = null;
    _value = null;
  }

  static bool tail(int seconds, int total, double speed) =>
      total >= 40 && seconds > 0 && speed.isFinite && speed > 0 &&
      total - seconds > 2 * speed && total - seconds <= 20 * speed;
}

/// Monotonic milliseconds since the play request. Only a new high-water
/// mark counts. A seek landing or a repeating timestamp is not growth.
final class StartupWindow {
  StartupWindow(this._high);
  int _high;
  int? _last;
  void sample(int end, int ms) {
    if (end - _high < 250) return;
    _high = end;
    _last = ms;
  }

  int get highWater => _high;
  bool get hasGrowth => _last != null;
  static const probeMs = 1500;
  // Following can request metadata earlier, but must protect the same
  // primary connection for as long as a home-page tap would.
  static const followingProbeMs = 900;
  static bool mediaOpenError(String message) {
    final s = message.trimLeft().toLowerCase();
    return RegExp(r'^(?:failed to open|cannot open|can not open)(?: external file)? (?:https?://|edl://)').hasMatch(s);
  }
  bool growing(int ms) => _last != null && ms - _last! < 3000;
  static const spareMs = 2000, renewMs = 3500, graceMs = 8000;
  static int firstCheck({required bool backup, required bool retried}) =>
      retried ? graceMs : backup ? spareMs : renewMs;

  static int errorDelay({required bool startup, required bool network,
      required bool backup}) => !startup ? 3000 : network && backup ? 500 : 1200;

  // Schedule against the original play request. Starting at 900 and adding
  // 500 each time would miss 2000, 3500, 8000 and the final 12000 deadline.
  static int nextCheckAfter(int ms) => ms < spareMs ? spareMs : (ms ~/ 500 + 1) * 500;

  bool due(int ms, {required bool backup, bool retried = false}) {
    if (ms >= 12000) return true;
    if (growing(ms)) return false;
    return ms >= firstCheck(backup: backup, retried: retried || hasGrowth);
  }

  static bool networkError(String raw) {
    // Never classify a host, signed query or file name as an error.
    final s = raw.toLowerCase().replaceAll(RegExp(r'https?://\S+'), '');
    return _tlsFailure.hasMatch(s) || RegExp(r'\b(?:http(?: error)?|status code) (?:40[134]|410|429|50[0234])\b|'
        r'\b(?:connection (?:refused|reset|timed out)|network is unreachable|'
        r'failed to resolve|name or service not known|'
        r'getaddrinfo failed|operation timed out)\b').hasMatch(s);
  }
}

/// Recent outcomes of the complete A/V route, never individual track blame.
final class StartupRoutes {
  final _rows = <String, List<(int, bool, int?)>>{};

  static String key(String video, String? audio) {
    String host(String url) {
      final u = Uri.tryParse(url);
      return u != null && (u.scheme == 'http' || u.scheme == 'https')
          ? u.host : '';
    }
    final v = host(video);
    final a = audio == null || audio.isEmpty ? '-' : host(audio);
    return v.isEmpty || a.isEmpty ? '' : '$v|$a';
  }

  void _expire(int now) {
    _rows.removeWhere((_, samples) {
      samples.removeWhere((s) => now - s.$1 >= 300000);
      return samples.isEmpty;
    });
  }

  void note(String key, int now, bool ok, {int? motionMs}) {
    if (key.isEmpty) return;
    _expire(now);
    final samples = _rows.remove(key) ?? <(int, bool, int?)>[];
    if (samples.length == 6) samples.removeAt(0);
    samples.add((now, ok, ok && motionMs != null && motionMs > 0 ? motionMs : null));
    if (_rows.length >= 32) _rows.remove(_rows.keys.first);
    _rows[key] = samples;
  }

  bool preferBackup(String main, String alt, int now) {
    if (main == alt) return false;
    _expire(now);
    final a = _rows[main], b = _rows[alt];
    if (a == null || b == null || !b.last.$2) return false;
    double rate(List<(int, bool, int?)> rows) =>
        rows.where((s) => s.$2).length / rows.length;
    final improvement = rate(b) - rate(a);
    if (!a.last.$2) return improvement >= 0.5;
    if (improvement < 0) return false;

    // Time from play() to continuous motion, excluding any prior failed route.
    int? median(List<(int, bool, int?)> rows) {
      final times = [for (final row in rows) if (row.$3 != null) row.$3!]..sort();
      if (times.length < 2) return null;
      final i = times.length ~/ 2;
      return (times[i] + times[(times.length - 1) ~/ 2]) ~/ 2;
    }
    final mainMs = median(a), altMs = median(b);
    return mainMs != null && altMs != null && mainMs - altMs >= 400 &&
        altMs * 4 <= mainMs * 3;
  }
}

/// One page opening only. Record real opens, never speculative replies.
/// Hosts are ranking hints only. Signed URLs are never spliced or logged.
final class StartupTrackHistory {
  final _opened = <(String, String)>{};
  final _failedVideo = <String>{}, _failedAudio = <String>{};
  bool _manualReconnectUsed = false;

  void opened(String video, String? audio, {String? failedTrack}) {
    _opened.add((video, audio ?? ''));
    if (failedTrack == '视频' || failedTrack == '双轨') _failedVideo.add(video);
    if (audio != null && audio.isNotEmpty &&
        (failedTrack == '音频' || failedTrack == '双轨')) {
      _failedAudio.add(audio);
    }
  }

  bool canReconnect(String video, String? audio, {required bool manual}) =>
      _opened.length == 1 && _opened.contains((video, audio ?? '')) &&
      !_failedVideo.contains(video) && !_failedAudio.contains(audio) &&
      (!manual || !_manualReconnectUsed);

  void manualReconnected() => _manualReconnectUsed = true;

  bool audioAvailable(String url) => !_failedAudio.contains(url);

  static Iterable<String> eligible(Iterable<String> urls, int now) =>
      urls.where((url) => _trackRejection(url, now) == null &&
          !_specialTrack(Uri.parse(url)));

  /// The caller supplies only fresh URLs for a single video/audio rendition.
  /// Prefer keeping a known-good track, then untried hosts, then fresh
  /// signatures. A different pairing may work after both original pairs fail.
  (String, String?)? choose(List<String> videos, List<String> audios, {
    required String currentVideo,
    required String? currentAudio,
    String? failedTrack,
  }) {
    final split = currentAudio?.isNotEmpty == true;
    final seenVideo = {for (final pair in _opened) pair.$1};
    final seenAudio = {for (final pair in _opened) pair.$2};
    String host(String url) => Uri.tryParse(url)?.host ?? '';
    final videoHosts = seenVideo.map(host).toSet();
    final audioHosts = seenAudio.map(host).toSet();
    int rank(String url, String? active, Set<String> seen, Set<String> hosts,
        bool preserve) {
      if (preserve && url == active) return 0;
      if (preserve && active != null && host(url) == host(active)) return 1;
      final cost = !hosts.contains(host(url)) ? 0 : !seen.contains(url) ? 3 : 4;
      return preserve ? cost + 10 : cost;
    }
    (String, String?)? best;
    int? bestCost;
    for (final v in videos) {
      if (_failedVideo.contains(v)) continue;
      final videoCost = rank(v, currentVideo, seenVideo, videoHosts, failedTrack == '音频');
      for (final a in (split ? audios : const [''])) {
        if (!audioAvailable(a) || _opened.contains((v, a))) continue;
        final cost = videoCost + (split
            ? rank(a, currentAudio, seenAudio, audioHosts, failedTrack == '视频') : 0);
        if (bestCost == null || cost < bestCost) {
          bestCost = cost;
          best = (v, split ? a : null);
        }
      }
    }
    return best;
  }
}
