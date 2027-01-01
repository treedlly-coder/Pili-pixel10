import 'package:PiliPlus/plugin/pl_player/media3_player.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/animated_webp.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('PiliPixel/media3');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  late Player player;
  late int id;
  Future<void> emit(int seq, Map<String, Object> fields) async {
    final data = channel.codec.encodeMethodCall(MethodCall('event', {
      'id': id, 'seq': seq, ...fields,
    }));
    await messenger.handlePlatformMessage(channel.name, data, (_) {});
    await Future<void>.delayed(Duration.zero);
  }

  setUp(() async {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (method) async {
      calls.add(method);
      return method.method == 'create' ? 42 : null;
    });
    player = await Player.create();
    id = calls.single.arguments['id'];
  });
  tearDown(() async {
    await player.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('two signed addresses stay independent; renewal keeps position and policy', () async {
    player.setMediaHeader(userAgent: 'test', referer: 'https://example.org/');
    const source = Media('https://example.org/v?x=a%20b', audio: 'https://example.org/a?x=1&y=2');
    final media = source.resume(const Duration(seconds: 7), 1234567, 8000);
    await player.open(media, play: false);
    expect(calls.last.arguments, containsPair('audio', source.audio));
    expect(calls.last.arguments, containsPair('video', source.uri));
    expect(calls.last.arguments, containsPair('play', false));
    expect(calls.last.arguments['headers']['Referer'], 'https://example.org/');
    await player.open(media.replaceSource(source.uri, 'https://example.org/b'));
    expect(calls.last.arguments, containsPair('startMs', 7000));
    expect(calls.last.arguments, containsPair('bufferBytes', 1234567));
    expect(calls.last.arguments, containsPair('bufferMs', 8000));
    expect(calls.last.arguments['audio'], endsWith('/b'));
  });
  test('stale frames, audio errors and positions cannot update a replaced source', () async {
    final errors = <String>[];
    final playing = <bool>[];
    int frames = 0;
    player.stream.firstFrame.listen((_) => frames++);
    player.stream.error.listen(errors.add);
    player.stream.playing.listen(playing.add);
    await player.open(const Media('one'));
    await emit(1, {'playing': true, 'firstFrame': true, 'positionMs': 1500});
    await player.open(const Media('two'), play: false);
    await emit(1, {'playing': true, 'error': 'HTTP 403', 'failedTrack': '音频',
      'positionMs': 1900, 'firstFrame': true});
    expect(errors, isEmpty);
    expect(player.state.nativePosition, isNull);
    expect(player.state.hasFrame, isFalse);
    expect(playing, [true, false]);
    await emit(2, {'positionMs': 80, 'ready': true, 'firstFrame': true, 'sampleRate': 48000});
    await emit(2, {'firstFrame': true, 'error': 'HTTP 403', 'failedTrack': '音频'});
    expect(player.state.nativePosition?.inMilliseconds, 80);
    expect(player.state.sampleRate, 48000);
    expect(player.state.failedTrack, '音频');
    expect(player.state.failed, isTrue);
    expect(errors, ['HTTP 403']);
    expect(frames, 2);
  });
  test('a new output waits for a frame without counting a second open', () async {
    int frames = 0;
    player.stream.firstFrame.listen((_) => frames++);
    await player.open(const Media('one'), play: false);
    await emit(1, {'firstFrame': true});
    await emit(1, {'firstFrame': false});
    expect(player.state.hasFrame, isFalse);
    expect(await player.screenshot(), isNull);
    await emit(1, {'firstFrame': true});
    expect(player.state.hasFrame, isTrue);
    expect(frames, 1);
  });
  test('a malformed ASS dialogue does not discard the next valid cue', () async {
    const lines = 'memory://Dialogue: 0,bad,0:00:01.00,D,,0,0,0,,skip\n'
        'Dialogue: 0,0:00:01.00,0:00:03.00,D,,0,0,0,,ok';
    expect(await player.setCaptions(lines), isTrue);
  });
  test('WebP retries only one valid backup after extraction fails', () async {
    const webp = MethodChannel('PiliPixel/webp');
    final seen = <String>[];
    messenger.setMockMethodCallHandler(webp, (method) async {
      seen.add(method.arguments['url'] as String);
      return null;
    });
    try {
      final result = await AnimatedWebp().export(const [
        'https://example.org/invalid',
        'https://a.bilivideo.com/a',
        'https://b.bilivideo.com/b',
        'https://c.bilivideo.com/c',
      ], 0, 1, WebpQuality.standard);
      expect(result, isNull);
      expect(seen, ['https://a.bilivideo.com/a', 'https://b.bilivideo.com/b']);
    } finally {
      messenger.setMockMethodCallHandler(webp, null);
    }
  });
  test('buffering cannot acknowledge a resume or skip the first ready position', () async {
    const target = Duration(seconds: 10);
    final positions = <Duration>[];
    player.stream.position.listen(positions.add);
    await player.open(const Media('one', start: target), play: false);
    await emit(1, {'positionMs': 10000, 'buffering': true, 'ready': false});
    expect(player.state.nativePosition, isNull);
    expect(positions, isEmpty);
    await emit(1, {'positionMs': 10000, 'buffering': false, 'ready': true});
    expect(player.state.nativePosition, target);
    expect(positions, [target]);
  });
  test('source renewal replaces every part and keeps global seek', () async {
    const parts = [(url: 'a', ms: 2000), (url: 'b', ms: 3000)];
    const next = [(url: 'c', ms: 2000), (url: 'd', ms: 3000)];
    const media = Media('a', segments: parts);
    await player.open(media.resume(const Duration(seconds: 3), 5000000, 5000)
        .replaceSource('c', null, segments: next));
    expect(calls.last.arguments['segments'][1]['url'], 'd');
    expect(calls.last.arguments['startMs'], 3000);
  });
  test('subtitles, gain, rate and teardown are independent of the media URL', () async {
    const vtt = 'memory://WEBVTT\n\n00:00:00.000 --> 00:00:10.000\n示例\n';
    expect(await player.setCaptions(vtt), isTrue);
    expect(await player.setCaptions(vtt, stillCurrent: () => false), isFalse);
    expect(await player.setCaptions('memory://malformed', secondary: true), isFalse);
    expect(await player.setCaptions(null), isTrue);
    await player.setRate(1.5);
    await player.setVolume(150);
    expect(calls.last.arguments['value'], 1.5);
    expect(player.state.rate, 1.5);
    await player.seek(const Duration(milliseconds: -1));
    expect(calls.last.arguments['ms'], 0);
    await player.dispose();
    await player.dispose();
    await emit(0, {'positionMs': 800});
    expect(player.state.nativePosition, isNull);
    expect(calls.where((x) => x.method == 'dispose'), hasLength(1));
  });
}
