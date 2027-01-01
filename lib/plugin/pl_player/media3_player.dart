import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

part 'media3_video.dart';

/// The two signed addresses travel independently. Never encode them into a
/// synthetic URL or include them in diagnostics.
final class Media {
  const Media(this.uri, {
    this.audio,
    this.start,
    this.live = false,
    this.segments = const [],
    this.bufferBytes = 16777216,
    this.bufferMs = 16000,
  });

  final String uri;
  final String? audio;
  final Duration? start;
  final bool live;
  final List<({String url, int ms})> segments;
  final int bufferBytes;
  final int bufferMs;

  Media replaceSource(String video, String? audio, {List<({String url, int ms})> segments = const []}) => Media(
    video, audio: audio, segments: segments, start: start, live: live,
    bufferBytes: bufferBytes, bufferMs: bufferMs,
  );

  Media resume(Duration at, int bytes, int ms) => Media(
    uri, audio: audio, start: at, live: live, segments: segments, bufferBytes: bytes, bufferMs: ms,
  );
}

final class PlayerState {
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  Duration buffer = Duration.zero;
  Duration? nativePosition;
  bool playing = false, buffering = false, completed = false;
  bool hasFrame = false, failed = false;
  double rate = 1, volume = 100;
  int? width, height, sampleRate, dropped;
  double? fps;
  String? decoder, codec, audioCodec, color, failedTrack;
}

final class PlayerStream {
  const PlayerStream({
    this.playing = const Stream.empty(),
    this.completed = const Stream.empty(),
    this.position = const Stream.empty(),
    this.duration = const Stream.empty(),
    this.buffer = const Stream.empty(),
    this.buffering = const Stream.empty(),
    this.size = const Stream.empty(),
    this.firstFrame = const Stream.empty(),
    this.error = const Stream.empty(),
  });
  final Stream<bool> playing, completed, buffering;
  final Stream<Duration> position, duration, buffer;
  final Stream<(int, int)> size;
  final Stream<void> firstFrame;
  final Stream<String> error;
}

class Player {
  Player._(this._id, this.textureId);
  final int _id, textureId;
  static const _channel = MethodChannel('PiliPixel/media3');
  static final _players = <int, Player>{};
  static int _next = 0;
  int _seq = 0;
  bool _disposed = false;
  bool get disposed => _disposed;
  static Future<Player> create({int bufferMs = 16000, int bufferBytes = 16777216}) async {
    if (_next == 0) {
      _channel.setMethodCallHandler((call) async {
        if (call.method != 'event') throw MissingPluginException();
        final args = call.arguments as Map;
        final player = _players[args['id']];
        if (player == null || player._disposed || player._seq != args['seq']) return;
        player._event(args);
      });
    }
    final id = ++_next;
    final texture = await _channel.invokeMethod<int>('create', {
      'id': id, 'bufferMs': bufferMs, 'bufferBytes': bufferBytes, 'backMs': 4000,
    });
    if (texture == null || texture < 0) {
      await _channel.invokeMethod<void>('dispose', {'id': id});
      throw StateError('Media3 video output unavailable');
    }
    return _players[id] = Player._(id, texture);
  }

  final state = PlayerState();
  final current = <Media>[];
  final _playing = StreamController<bool>.broadcast();
  final _completed = StreamController<bool>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _buffer = StreamController<Duration>.broadcast();
  final _buffering = StreamController<bool>.broadcast();
  final _size = StreamController<(int, int)>.broadcast();
  bool _reportedFirstFrame = false;
  final _firstFrame = StreamController<void>.broadcast();
  final _error = StreamController<String>.broadcast();
  final _visual = ValueNotifier<int>(0);
  final _captions = ValueNotifier<(String, String)>(('', ''));
  final _primary = _SubtitleTrack(), _secondary = _SubtitleTrack();
  final _adjustments = <String, int>{};
  Map<String, String> _headers = const {};
  late final stream = PlayerStream(
    playing: _playing.stream, completed: _completed.stream,
    position: _position.stream, duration: _duration.stream,
    buffer: _buffer.stream, buffering: _buffering.stream,
    size: _size.stream, firstFrame: _firstFrame.stream, error: _error.stream,
  );

  void setMediaHeader({required String userAgent, required String referer}) {
    _headers = {'User-Agent': userAgent, 'Referer': referer};
  }

  void _event(Map event) {
    final previous = (state.width, state.height, state.fps, state.color, state.codec);
    if (event['width'] case final int v when v > 0) state.width = v;
    if (event['height'] case final int v when v > 0) state.height = v;
    if (event['fps'] case final num v when v > 0) state.fps = v.toDouble();
    if (event['sampleRate'] case final int v when v > 0) state.sampleRate = v;
    if (event['dropped'] case final int v) state.dropped = v;
    if (event['decoder'] case final String v) state.decoder = v;
    if (event['codec'] case final String v) state.codec = v;
    if (event['audioCodec'] case final String v) state.audioCodec = v;
    if (event['color'] case final String v) state.color = v;
    if (previous != (state.width, state.height, state.fps, state.color, state.codec)) {
      _size.add((state.width ?? 0, state.height ?? 0));
      _visual.value++;
    }
    if (event['durationMs'] case final int ms when ms > 0 && ms != state.duration.inMilliseconds) {
      _duration.add(state.duration = Duration(milliseconds: ms));
    }
    if (event['bufferMs'] case final int ms when ms >= 0 && ms != state.buffer.inMilliseconds) {
      _buffer.add(state.buffer = Duration(milliseconds: ms));
    }
    if (event['buffering'] case final bool v when v != state.buffering) {
      _buffering.add(state.buffering = v);
    }
    if (event['playing'] case final bool v when v != state.playing) {
      _playing.add(state.playing = v);
    }
    // While preparing, ExoPlayer can report the requested seek location
    // before any track has loaded. Never confirm a resume with this value.
    final confirmed = event['ready'] == true || event['completed'] == true;
    if (event['positionMs'] case final int ms when ms >= 0 && confirmed) {
      final firstPosition = state.nativePosition == null;
      final pos = Duration(milliseconds: ms);
      state.nativePosition = pos;
      if (firstPosition || pos != state.position) {
        _position.add(state.position = pos);
        _updateCaptions();
      }
    }
    if (event['firstFrame'] case final bool visible when visible != state.hasFrame) {
      state.hasFrame = visible;
      _visual.value++;
      if (visible && !_reportedFirstFrame) {
        _reportedFirstFrame = true;
        _firstFrame.add(null);
      }
    }
    if (event['completed'] case final bool v when v != state.completed) {
      _completed.add(state.completed = v);
    }
    if (event['error'] case final String message) {
      state.failed = true;
      state.failedTrack = event['failedTrack'] as String?;
      _error.add(message);
    }
  }

  Future<void> _command(String name, [Map<String, Object?> args = const {}]) async {
    if (_disposed) return;
    await _channel.invokeMethod<void>(name, {'id': _id, ...args});
  }

  Future<void> open(Media media, {bool play = true}) async {
    if (_disposed) throw StateError('Media3 player disposed');
    final seq = ++_seq;
    _reportedFirstFrame = false;
    current..clear()..add(media);
    if (state.playing) _playing.add(false);
    if (state.completed) _completed.add(false);
    if (state.buffering) _buffering.add(false);
    state
      ..playing = false
      ..buffering = false
      ..completed = false
      ..hasFrame = false
      ..width = null
      ..height = null
      ..fps = null
      ..codec = null
      ..color = null
      ..audioCodec = null
      ..sampleRate = null
      ..decoder = null
      ..dropped = null
      ..failed = false
      ..failedTrack = null
      ..position = media.start ?? Duration.zero
      ..nativePosition = null
      ..duration = Duration.zero
      ..buffer = Duration.zero;
    _visual.value++;
    _updateCaptions();
    await _command('open', {
      'seq': seq, 'video': media.uri, 'audio': media.audio,
      if (media.segments.length > 1)
        'segments': [for (final part in media.segments) {'url': part.url, 'ms': part.ms}],
      'startMs': math.max(0, state.position.inMilliseconds), 'live': media.live,
      'headers': _headers, 'play': play, 'bufferMs': media.bufferMs,
      'bufferBytes': media.bufferBytes,
    });
  }

  Future<void> play() => _command('play');
  Future<void> pause() => _command('pause');
  Future<void> seek(Duration position) =>
      _command('seek', {'ms': math.max(0, position.inMilliseconds)});
  Future<void> setRate(double rate) async {
    if (!rate.isFinite || rate <= 0) return;
    rate = rate.clamp(0.25, 4.0).toDouble();
    await _command('rate', {'value': rate});
    state.rate = rate;
  }
  Future<void> setVolume(double percent) async {
    if (!percent.isFinite) return;
    final value = percent.clamp(0.0, 300.0).toDouble();
    await _command('volume', {'value': value / 100});
    state.volume = value;
  }
  void setAudioDelay(int ms) {
    unawaited(_command('delay', {'ms': ms}).catchError((Object _) {}));
  }
  void setPicture(String property, int value) {
    if (_disposed || (_adjustments[property] ?? 0) == value) return;
    _adjustments[property] = value;
    _visual.value++;
  }
  Future<ui.Image?> screenshot() async {
    if (_disposed || !state.hasFrame) return null;
    final seq = _seq;
    try {
      final bytes = await _channel.invokeMethod<Uint8List>('screenshot', {'id': _id});
      if (bytes == null || _disposed || seq != _seq) return null;
      final codec = await ui.instantiateImageCodec(bytes);
      try {
        final image = (await codec.getNextFrame()).image;
        if (!_disposed && seq == _seq) return image;
        image.dispose();
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return null;
    }
    return null;
  }
  Future<bool> setCaptions(String? source, {bool secondary = false, bool Function()? stillCurrent}) async {
    final track = secondary ? _secondary : _primary;
    final applied = await track.load(source, () => !_disposed && (stillCurrent?.call() ?? true));
    if (_disposed || !applied) return false;
    _updateCaptions();
    return true;
  }
  void _updateCaptions() {
    final ms = state.position.inMilliseconds;
    _captions.value = (_primary.textAt(ms), _secondary.textAt(ms));
  }
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _players.remove(_id);
    current.clear();
    _headers = const {};
    for (final stream in [_playing, _completed, _position, _duration,
        _buffer, _buffering, _size, _firstFrame, _error]) {
      unawaited(stream.close());
    }
    _visual.dispose();
    _captions.dispose();
    await _channel.invokeMethod<void>('dispose', {'id': _id});
  }
}
