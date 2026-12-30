import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/utils/pixel_images.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('PiliNara');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      final path = (call.arguments as Map)['path'];
      if (path == '/cache/disconnected') throw PlatformException(code: 'detached');
      return path != '/cache/rejected';
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('original bytes and signed URLs never cross the image channel', () async {
    final images = PixelImages((_) async => File('/cache/cachedImage'));
    for (final action in PixelImageAction.values) {
      expect(await images.send(action, 'https://example.org/pic?t=private'), isTrue);
      expect(calls.last.method, 'pixelImage');
      expect(calls.last.arguments, {'action': action.name, 'path': '/cache/cachedImage'});
    }
  });

  test('partial failures preserve cache files and allow later saves', () async {
    final dir = await Directory.systemTemp.createTemp('pilipixel_images_');
    addTearDown(() => dir.delete(recursive: true));
    final cached = await File('${dir.path}/source').writeAsString('original');
    final images = PixelImages((url) async {
      if (url == 'missing') throw const FileSystemException('missing');
      if (url == 'cached') return cached;
      return File('/cache/$url');
    });
    expect(await images.save([]), 0);
    expect(calls, isEmpty);
    expect(await images.save(['cached', 'missing', 'rejected', 'disconnected', 'last']), 2);
    expect(calls, hasLength(4));
    expect(await cached.readAsString(), 'original');
    expect(calls.map((call) => (call.arguments as Map)['path']), contains('/cache/last'));
  });

  test('a late cache completion cannot publish, copy or launch the chooser', () async {
    final hold = Completer<File>();
    var loads = 0;
    final images = PixelImages((_) {
      loads++;
      return hold.future;
    }, loadTimeout: Duration.zero);
    expect(await images.save(['a', 'b', 'c']), 0);
    expect(loads, 2);
    expect(await images.send(PixelImageAction.share, 'a'), isFalse);
    expect(await images.send(PixelImageAction.copy, 'b'), isFalse);
    hold.complete(File('/cache/late'));
    await Future<void>.delayed(Duration.zero);
    expect(calls, isEmpty);
  });

  test('batch saving performs at most two concurrent cache lookups', () async {
    final hold = Completer<void>();
    var started = 0;
    final images = PixelImages((url) async {
      started++;
      await hold.future;
      return File('/cache/$url');
    });
    final saved = images.save(['a', 'b', 'c', 'd']);
    expect(started, 2);
    hold.complete();
    expect(await saved, 4);
    expect(started, 4);
  });
}
