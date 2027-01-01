// Entry point for the disposable x86_64 emulator APK only.
// Synthetic 320x180 AVC clip. Exercise independently addressed streams with six seconds of silent AAC.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/main.dart' as app;
import 'package:PiliPlus/utils/pixel_brightness.dart';
import 'package:PiliPlus/utils/pixel_display.dart';
import 'package:PiliPlus/utils/pixel_volume.dart';
import 'package:PiliPlus/common/widgets/pixel_motion.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/plugin/pl_player/view/view.dart' show PixelPortraitControls;
import 'package:PiliPlus/common/widgets/progress_bar/audio_video_progress_bar.dart' show ProgressBar;
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/pixel_engine.dart';
import 'package:PiliPlus/plugin/pl_player/media3_player.dart' as m3;
import 'package:PiliPlus/utils/cache_manager.dart';
import 'package:PiliPlus/utils/pixel_images.dart';
import 'package:PiliPlus/utils/pixel_performance.dart';
import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:PiliPlus/utils/pixel_playback.dart';
import 'package:app_links/app_links.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';

import 'pixel_settings_smoke.dart';

Future<void> main() async {
  await app.main();
  await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
  await Future<void>.delayed(const Duration(seconds: 4));
  try {
    // Separate cold launches. Keep external checks out of all timed offline trials.
    final launch = await AppLinks().getInitialLink();
    if (launch?.scheme == 'pilipixel-shortcut') return;
    if (launch?.toString() == 'bilibili://main/pixel-ci/settings') {
      await runSearchPreferencesCheck();
      return;
    }
    if (launch?.toString() == 'bilibili://main/pixel-ci/exchange') {
      await _checkExchange().timeout(const Duration(seconds: 75));
      return;
    }
    await _check().timeout(const Duration(seconds: 40));
    if (WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.light) {
      await _formats().timeout(const Duration(seconds: 18));
    }
    await _checkNative().timeout(const Duration(seconds: 12));
    debugPrint('PiliPixelSmoke PASS');
  } catch (error, stack) {
    debugPrint('PiliPixelSmoke FAIL $error $stack');
  }
}

const _png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

// This test never obtains a signed URL. The AVD routes these HTTP requests
// through the emulator's virtual router to our host's loopback-only fixture.
Future<void> _checkExchange() async {
  debugPrint('PiliPixelExchange waiting for cellular');
  for (var i = 0; i < 60; i++) {
    await PixelRuntime.inspect();
    if (PixelRuntime.conditions.contains('查看时 蜂窝')) break;
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  if (!PixelRuntime.conditions.contains('查看时 蜂窝')) {
    throw StateError('AVD did not report cellular transport');
  }
  if (await PixelRuntime.predictionLink() != null) {
    throw StateError('Wi-Fi-only prediction allowed on cellular');
  }
  final controller = VideoDetailController().plPlayerController..enableHeart = false;
  PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'cellular', type: null));
  try {
    const start = Duration(seconds: 2);
    for (final feed in [PlayFeed.home, PlayFeed.following]) {
      final origin = 'http://10.0.2.2:17420/${feed.name}';
      await controller.setDataSource(
        NetworkSource(videoSource: '$origin/clip.mp4', audioSource: '$origin/audio.m4a'),
        attempt: PlayAttempt(PixelRuntime.elapsed, false)..feed = feed,
        entry: PlayEntry.manual, seekTo: start,
        width: 320, height: 180, duration: const Duration(seconds: 6),
      );
      final player = controller.videoPlayerController!;
      final row = PixelRuntime.lastOpen!;
      for (var i = 0; i < 80; i++) {
        if (controller.startupFailed.value ||
            (row.advanced && player.state.position.inMilliseconds >= 2500)) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final position = player.state.position.inMilliseconds;
      final hz = player.state.sampleRate ?? 0;
      await PixelRuntime.inspect();
      if (!PixelRuntime.conditions.contains('查看时 蜂窝') || !row.split || !row.advanced ||
          row.reopens != 0 || row.lookups != 0 || row.triggerMs != null ||
          controller.startupFailed.value || !player.state.hasFrame || position < 2500 || hz < 8000 ||
          player.current.last.start != start || row.startMs != start.inMilliseconds) {
        throw StateError('Emulated cellular ${feed.name} ${position}ms ${hz}Hz ${row.summary}');
      }
      debugPrint('PiliPixelExchange cellular PASS ${feed.name} ${position}ms ${hz}Hz');
      await controller.pause();
    }
  } finally {
    controller.dispose();
  }
  final dir = await Directory(CacheManager.manager.cacheDir).create(recursive: true);
  final file = await File('${dir.path}/exchange-fixture').writeAsBytes(base64Decode(_png));
  try {
    final images = PixelImages((path) async => File(path));
    if (!await images.send(PixelImageAction.copy, file.path)) {
      throw StateError('Clipboard rejected');
    }
    // Let Android dismiss its transient clipboard preview before the share sheet.
    await Future<void>.delayed(const Duration(seconds: 6));
    if (!await images.send(PixelImageAction.share, file.path)) {
      throw StateError('Share rejected');
    }
  } finally {
    await file.delete();
  }
  debugPrint('PiliPixelExchange chooser launched');
}

// Runs after the player checks, using the real image cache directory on a disposable device.
Future<void> _checkNative() async {
  final dir = await Directory(CacheManager.manager.cacheDir).create(recursive: true);
  final name = 'pixel-${DateTime.now().microsecondsSinceEpoch}';
  final png = base64Decode(_png);
  final good = await File('${dir.path}/$name').writeAsBytes(png);
  final bad = await File('${dir.path}/$name.png').writeAsString('invalid');
  final outside = await File('${dir.parent.path}/$name').writeAsBytes(png);
  try {
    final images = PixelImages((path) async => File(path));
    if (await images.save([good.path, bad.path, outside.path]) != 1 ||
        !await images.send(PixelImageAction.copy, good.path) ||
        await images.send(PixelImageAction.copy, outside.path) ||
        await good.length() != png.length) {
      throw StateError('Native image isolation or publication');
    }
  } finally {
    for (final file in [good, bad, outside]) {
      await file.delete();
    }
  }
  // Exercise the actual dependency's cache key and extension handling. This
  // loopback fixture is separate from the completed player scenarios above.
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final url = 'http://127.0.0.1:${server.port}/$name.png';
  var requests = 0;
  server.listen((request) async {
    requests++;
    request.response
      ..headers.contentType = ContentType('image', 'png')
      ..contentLength = png.length
      ..add(png);
    await request.response.close();
  });
  final cache = CacheManager.manager;
  try {
    final images = PixelImages((url) => cache.getSingleFile(url));
    if (!await images.send(PixelImageAction.save, url) ||
        !await images.send(PixelImageAction.copy, url) ||
        requests != 1) {
      throw StateError('Image cache download, reuse or native export');
    }
    final cached = await cache.getFileFromCache(url);
    if (cached == null || base64Encode(await cached.file.readAsBytes()) != base64Encode(png)) {
      throw StateError('Original cached PNG lost or modified');
    }
  } finally {
    await server.close(force: true);
    await cache.removeFile(url);
  }
  debugPrint('PiliPixelSmoke native images PASS loopback cache reuse and isolation');
  await PixelRuntime.inspect();
  if (!PixelRuntime.conditions.contains('查看时') ||
      !PixelRuntime.sections[1].contains('系统报告') ||
      !PixelRuntime.sections[2].contains('120 Hz 占') ||
      !await PixelPerformance.open(ThemeUtils.theme.colorScheme)) {
    throw StateError('Native performance snapshot');
  }
}

// This entry point is only used for the disposable emulator APK.
Future<void> _checkDisplay() async {
  final bridge = PixelDisplay.shared;
  final initial = await bridge.inspect();
  if (initial == null || initial.modes.isEmpty || initial.actual <= 0 ||
      initial.reason == 'pending' || !initial.modes.contains(initial.active)) {
    throw StateError('Native display snapshot');
  }
  if (initial.dwell.isEmpty || initial.dwell.values.any((ms) => ms < 0)) {
    throw StateError('Foreground display accounting');
  }
  final mode = initial.active;
  final modeId = int.parse(mode.split(' ').first.substring(1));
  if (modeId <= 0 || !await bridge.select(mode)) throw StateError('Manual mode');
  final manual = (await bridge.inspect())!;
  if (manual.preferred != modeId || manual.request != 0 ||
      manual.reason != 'manual' || manual.selected != mode) {
    throw StateError('Conflicting mode and rate');
  }
  await PixelRuntime.send('pixelScroll', true);
  await Future<void>.delayed(const Duration(milliseconds: 40));
  await PixelRuntime.send('pixelScroll', false);
  final stopped = (await bridge.inspect())!;
  await Future<void>.delayed(const Duration(milliseconds: 25));
  final stable = (await bridge.inspect())!;
  if (stopped.lastScrollDwell.isEmpty || stopped.scrollDwell.isEmpty ||
      stopped.scrollReport != stable.scrollReport || stable.writes != manual.writes) {
    throw StateError('Manual observation must stop without requesting a rate');
  }
  debugPrint('PiliPixelSmoke scroll dwell PASS ${stable.scrollDwell}');
  if (!await bridge.select(mode)) throw StateError('Repeat mode');
  final repeated = (await bridge.inspect())!;
  if (manual.writes != repeated.writes || manual.duplicates >= repeated.duplicates) {
    throw StateError('Redundant window write');
  }
  if (await bridge.select('#$modeId 1x1 @ 1Hz') ||
      (await bridge.inspect())?.selected != mode) throw StateError('Stale mode');
  if (!await bridge.select(DisplaySnapshot.auto)) throw StateError('Auto mode');
  final auto = (await bridge.inspect())!;
  if (auto.selected != DisplaySnapshot.auto || auto.preferred != 0 ||
      GStorage.setting.get(SettingBoxKey.displayMode) != DisplaySnapshot.auto) {
    throw StateError('Display restore');
  }
  if (auto.changes < initial.changes || initial.dwell.entries.any(
      (e) => (auto.dwell[e.key] ?? -1) < e.value)) {
    throw StateError('Non-monotonic foreground display totals');
  }
  debugPrint('PiliPixelSmoke display PASS modes=${initial.modes.length} '
      'active=$modeId actual=${initial.actual} writes=${auto.writes} '
      'changes=${auto.changes} dwell=${auto.dwell}');
}

Future<void> _checkVolume() async {
  final initial = await PixelVolume.read();
  if (initial == null || initial.fixed) throw StateError('Media route unavailable');
  final manager = PixelVolume.shared;
  final owner = Object();
  final events = <double>[];
  manager.attach(owner, events.add);
  try {
    await Future<void>.delayed(const Duration(milliseconds: 160));
    final step = initial.index > initial.low ? initial.index - 1 : initial.index + 1;
    final next = (step - initial.low) / (initial.high - initial.low);
    final stale = MediaLevel(initial.index, initial.low, initial.high, 'invalid-route', false);
    if (await PixelVolume.write(stale, next) != null ||
        (await PixelVolume.read())?.index != initial.index) {
      throw StateError('Stale route wrote to media output');
    }
    manager.request(next);
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (events.isNotEmpty && events.last == next) break;
    }
    if (events.isEmpty || events.last != next || (await PixelVolume.read())?.index != step) {
      throw StateError('Native media level was not applied');
    }
  } finally {
    manager.detach(owner);
    final current = await PixelVolume.read();
    if (current != null && initial.sameDevice(current)) {
      await PixelVolume.write(current, initial.value);
    }
  }
  if ((await PixelVolume.read())?.index != initial.index) throw StateError('Volume restore');
  debugPrint('PiliPixelSmoke volume PASS');
}

Future<void> _checkLight() async {
  final initial = await PixelBrightness.inspectWindow();
  if (initial == null) throw StateError('No window');
  final page = PixelBrightness()..show();
  final other = PixelBrightness();
  final value = Completer<double>();
  final id = page.generation;
  try {
    for (var i = 0; i < 10; i++) {
      page.drag(id, .005, (v) => value.complete(v));
    }
    final target = await value.future.timeout(const Duration(seconds: 2));
    Future<void> check(double expected) async {
      final actual = await PixelBrightness.inspectWindow();
      if (actual == null || (expected - actual).abs() > .0001) {
        throw StateError('Window mismatch $actual / $expected');
      }
    }
    await check(target);
    other.show();
    page.hide();
    await check(initial);
    page.show();
    await check(target);
    page.drag(id, -.4, (_) => throw StateError('Stale gesture'));
    await WidgetsBinding.instance.endOfFrame;
    await check(target);
    page.hide();
    await check(initial);
    debugPrint('PiliPixelSmoke window brightness PASS');
  } finally {
    page.hide();
    other.hide();
  }
}

// One clock and video gate per synthetic source, independent of late range
// requests from the preceding source. Only present in the emulator entry.
final class _SlowTrial {
  final clock = Stopwatch();
  final tracks = <String>{};
  int? videoAt, audioAt, videoSent, audioSent;
  int delayed = 0;
  Future<void>? gate;

  Future<void> delayVideo() async {
    final before = clock.elapsedMilliseconds;
    await Future<void>.delayed(const Duration(milliseconds: 1560));
    delayed = clock.elapsedMilliseconds - before;
  }
}

Future<void> _check() async {
  await _checkDisplay();
  await _checkLight();
  await _checkVolume();
  Element? nav;
  void locate(Element element) {
    if (element.widget is PixelNavigation) nav = element;
    element.visitChildren(locate);
  }
  WidgetsBinding.instance.rootElement!.visitChildren(locate);
  if (nav == null) throw StateError('Missing Pixel navigation');
  final labels = (nav!.widget as PixelNavigation).labels;
  var visibleLabels = 0;
  void inspect(Element element) {
    final widget = element.widget;
    if (widget is Text && labels.contains(widget.data)) visibleLabels++;
    element.visitChildren(inspect);
  }
  nav!.visitChildren(inspect);
  if (visibleLabels != 0 || labels.length < 2) throw StateError('Invalid icon-only bar');
  debugPrint('PiliPixelSmoke icon bar PASS');
  // Disposable emulator only. Check a settings round trip using synthetic data.
  final secrets = {
    SettingBoxKey.systemProxyHost: 'local-only-021',
    SettingBoxKey.buvid: 'local-only-021',
  };
  await GStorage.setting.putAll(secrets);
  try {
    const retired = ['setSystemBrightness', 'webdavPassword', 'aiApiKey', 'enableAiChat', 'aiPromptTemplates'];
    await GStorage.setting.putAll({for (final k in retired) k: 'local-only-021'});
    final snapshot = GStorage.exportAllSettings();
    if (snapshot.contains('local-only-021')) throw StateError('Sensitive export');
    final backup = jsonDecode(snapshot) as Map<String, dynamic>;
    backup[GStorage.setting.name][SettingBoxKey.systemProxyHost] = 'imported';
    for (final key in retired) {
      backup[GStorage.setting.name][key] = 'obsolete';
    }
    await GStorage.importAllJsonSettings(backup);
    if (retired.any((key) => GStorage.setting.containsKey(key))) {
      throw StateError('Obsolete settings restored');
    }
    for (final key in secrets.keys) {
      if (GStorage.setting.get(key) != secrets[key]) throw StateError('Secret replaced');
    }
    debugPrint('PiliPixelSmoke settings PASS');
  } finally {
    await GStorage.setting.deleteAll(secrets.keys);
  }
  await GStorage.setting.putAll({
    SettingBoxKey.bufferSec: 16.0,
    SettingBoxKey.bufferSize: 4.0,
  });
  if (!Pref.customVodBuffer) throw StateError('Manual values lost');
  await Pref.restoreVodBuffer();
  if (Pref.customVodBuffer || Pref.bufferSize != 4.0 || Pref.bufferSec != 16.0) {
    throw StateError('Restore automatic VOD buffering failed');
  }
  debugPrint('PiliPixelSmoke buffer restore PASS');
  final dir = await getTemporaryDirectory();
  final clip = await File('${dir.path}/sample.mp4').writeAsBytes(base64Decode(_clip));
  // Exercise actual HTTP demuxing without connecting to any external service.
  final fixture = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final origin = 'http://127.0.0.1:${fixture.port}';
  final served = <String>{};
  final trials = <String, _SlowTrial>{};
  var backupHits = 0;
  fixture.listen((request) async {
    final path = request.uri.path;
    final out = request.response;
    final trial = trials[request.uri.queryParameters['trial']];
    if (path == '/slow.mp4' || path == '/slow.m4a') {
      if (trial == null) {
        out.statusCode = HttpStatus.badRequest;
        await out.close();
        return;
      }
      if (path == '/slow.mp4') {
        trial.videoAt ??= trial.clock.elapsedMilliseconds;
        await (trial.gate ??= trial.delayVideo());
      } else {
        trial.audioAt ??= trial.clock.elapsedMilliseconds;
      }
    }
    if (path == '/denied' || path == '/bad-backup') {
      if (path == '/bad-backup') backupHits++;
      served.add(path);
      out.statusCode = HttpStatus.forbidden;
      await out.close();
      return;
    }
    if (path == '/silent-stall') {
      // Intentionally leave the local HTTP request unanswered until teardown.
      served.add(path);
      return;
    }
    final audio = path == '/silence.m4a' || path == '/slow.m4a';
    if (path != '/sample.mp4' && path != '/slow.mp4' && !audio) {
      out.statusCode = HttpStatus.notFound;
    } else {
      final bytes = base64Decode(audio ? _silence : _clip);
      out.headers.set('Content-Type', audio ? 'audio/mp4' : 'video/mp4');
      out.contentLength = bytes.length;
      out.add(bytes);
      if (trial != null) {
        if (audio) {
          trial.audioSent ??= trial.clock.elapsedMilliseconds;
        } else {
          trial.videoSent ??= trial.clock.elapsedMilliseconds;
        }
        trial.tracks.add(path);
      } else {
        served.add(path);
      }
    }
    await out.close();
  });
  final warm = WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
  if (warm) await PixelEngine.instance.prepare();
  final detail = VideoDetailController();
  final controller = detail.plPlayerController..enableHeart = false;
  final dockKey = GlobalKey();
  PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'smoke', type: null));
  OverlayEntry? overlay;
  try {
    for (var i = 0; i < 2; i++) {
      final file = i == 0 ? clip : await clip.copy('${dir.path}/next.mp4');
      final split = warm == (i == 0);
      final began = PixelRuntime.elapsed;
      await controller.setDataSource(
        NetworkSource(videoSource: split ? '$origin/sample.mp4' : file.path,
            audioSource: split ? '$origin/silence.m4a' : null),
        request: (start: began, addressMs: 0),
        videoBitsPerSecond: 8000000,
        width: 320, height: 180, duration: const Duration(seconds: 6),
      );
      final output = controller.videoController;
      if (output == null) throw StateError('Video output not created');
      final host = Get.key.currentState?.overlay;
      if (overlay == null && host != null) {
        overlay = OverlayEntry(builder: (_) => Positioned(
          left: 0, top: 76, right: 0,
          child: IgnorePointer(child: Column(mainAxisSize: MainAxisSize.min, children: [
            AspectRatio(aspectRatio: 16/9, child: m3.SimpleVideo(controller: output)),
            PixelPortraitControls(key: dockKey, controller: controller, detail: detail),
          ])),
        ));
        host.insert(overlay);
      }
      for (var n = 0; n < 120; n++) {
        final trace = PixelRuntime.latestPlay;
        if (trace != null && (i == 0 ? trace.frameMs != null
            : trace.reused && trace.restartMs != null)) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final trace = PixelRuntime.latestPlay;
      debugPrint('PiliPixelSmoke attempt=$i split=$split warmRequested=$warm hit=${trace?.warmed} '
          'total=${trace?.requestToReadyMs} bytes=${trace?.forwardBytes} '
          'frame=${trace?.frameMs} restart=${trace?.restartMs} '
          'status=${trace?.warmStatus} openAt=${trace?.openStartMs} bufferAt=${trace?.bufferStartMs} lateParams=${trace?.lateParamsMs} params=${trace?.parameterTime} engine=${trace?.engineMs} surface=${trace?.surfaceMs} buffer=${trace?.bufferMs}');
      if (trace == null || trace.requestToReadyMs == null ||
          trace.forwardBytes != 4 * 1024 * 1024 || trace.openStartMs == null ||
          (trace.bufferStartMs != null && trace.bufferStartMs! < trace.openStartMs!) ||
          (trace.lateParamsMs != null && (trace.frameMs == null ||
              trace.lateParamsMs! < trace.frameMs!)) ||
          (i == 0 ? trace.frameMs == null
          : !trace.reused || trace.restartMs == null || trace.frameMs != null)) {
        throw StateError('Missing or stale playback measurement');
      }
      final active = controller.videoPlayerController!;
      final startPosition = active.state.position;
      for (var n = 0; n < 30; n++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if ((active.state.position - startPosition).inMilliseconds >= 250) break;
      }
      final elapsed = (active.state.position - startPosition).inMilliseconds;
      if (!active.state.hasFrame || elapsed < 250) {
        throw StateError('No frame or position growth: split=$split, $elapsed ms');
      }
      if (split) {
        final hz = active.state.sampleRate ?? 0;
        if (served.length != 2 || hz < 8000) {
          throw StateError('Split playback failed: ${served.length} tracks, ${elapsed}ms, ${hz}Hz');
        }
        debugPrint('PiliPixelSmoke HTTP split PASS ${elapsed}ms ${hz}Hz');
      }
      debugPrint('PiliPixelSmoke cache window ${trace.cacheSummary}');
      await WidgetsBinding.instance.endOfFrame;
      final dock = dockKey.currentContext;
      bool hasTrack = false;
      void visit(Element element) {
        if (element.widget is ProgressBar) hasTrack = true;
        element.visitChildren(visit);
      }
      dock?.visitChildElements(visit);
      final box = dock?.size;
      if (!hasTrack || box == null || box.height < 100 || box.height > 180) {
        throw StateError('Missing or invalid playback controls ($box)');
      }
      final scaler = MediaQuery.textScalerOf(dock!);
      debugPrint('PiliPixelSmoke dock=${box.width}x${box.height} time=${scaler.scale(13)}');
      await Future<void>.delayed(Duration(milliseconds: i == 0 ? 2200 : 400));
    }
    await controller.pause();
    await Future<void>.delayed(const Duration(milliseconds: 650));
    if (controller.videoPlayerController?.state.playing == true) throw StateError("Pause failed");
    // Exercise the real controller and gain engine on a paused silent clip.
    if (!await PlPlayerController.changeVolumeMode(true)) throw StateError('Independent mode');
    await controller.handleDuck(true);
    if (await PlPlayerController.changeVolumeMode(false)) throw StateError('Duck bypass');
    await controller.setVolume(.2, showIndicator: false);
    await controller.handleDuck(false);
    if (controller.volume.value != .2 || !Pref.enableAppVolume) throw StateError('Duck restored stale gain');
    final before = await PixelVolume.read();
    if (before == null || before.fixed) throw StateError('Missing output before handoff');
    try {
      if (!await PlPlayerController.changeVolumeMode(false) || Pref.enableAppVolume) {
        throw StateError('Volume mode commit');
      }
      final actual = await PixelVolume.read();
      if (actual == null || !before.sameDevice(actual) ||
          actual.index > (before.index * .2).floor() ||
          controller.videoPlayerController?.state.playing == true) {
        throw StateError('Unverified gain handoff or unexpected playback');
      }
    } finally {
      // Only the disposable emulator fixture restores its starting level.
      final now = await PixelVolume.read();
      if (now != null && before.sameDevice(now)) await PixelVolume.write(now, before.value);
    }
    if ((await PixelVolume.read())?.index != before.index) throw StateError('Mode restore');
    debugPrint('PiliPixelSmoke controller gain PASS');
    await controller.setPlaybackSpeed(1.25);
    await controller.setPlaybackSpeed(1.0);
    for (var n = 0; n < 20 && controller.videoPlayerController?.state.rate != 1.0; n++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (controller.videoPlayerController?.state.rate != 1.0) throw StateError('Rate reset failed');
    await PixelRuntime.inspect();
    if (PixelRuntime.history.length != 2 ||
        !PixelRuntime.summary.contains('复用就绪　1 次') ||
        !PixelRuntime.summary.contains('温控') ||
        PixelRuntime.summary.contains(dir.path)) {
      throw StateError('Playback history or conditions unavailable');
    }
    debugPrint('PiliPixelSmoke report PASS ${PixelRuntime.conditions.split('\n').first}');
    debugPrint('PiliPixelSmoke pause and rate PASS');
    for (final (early, interruption) in [
      (false, 'none'),
      if (warm) ...[(true, 'none'), (true, 'probe'), (true, 'switch')],
    ]) {
      final start = Duration(seconds: warm ? 2 : 0);
      served.clear();
      final primary = warm && !early ? '/denied' : '/silent-stall';
      final stalled = NetworkSource(videoSource: '$origin$primary',
          audioSource: early ? '$origin/silence.m4a' : null);
      final backup = NetworkSource(videoSource: '$origin/sample.mp4', audioSource: '$origin/silence.m4a');
      var renewals = 0;
      // Force an in-flight lookup to complete during the interruption. Do not
      // depend on the order of a timer tick and the player's microtasks.
      final reply = interruption == 'switch' ? Completer<void>() : null;
      bool? replyValid;
      final watch = Stopwatch()..start();
      await controller.setDataSource(stalled, startupFallback: warm ? null : backup,
        attempt: warm ? (PlayAttempt(PixelRuntime.elapsed, false)..feed = PlayFeed.following) : null,
        entry: warm ? PlayEntry.manual : PlayEntry.other,
        earlyRenewal: early,
        freshTracks: (previous, current) async {
          renewals++;
          if (reply != null && renewals == 1) {
            await reply.future;
            replyValid = current();
          }
          return current() ? backup : null;
        }, seekTo: start,
        width: 320, height: 180, duration: const Duration(seconds: 6));
      final player = controller.videoPlayerController!;
      if (interruption != 'none') {
        // Inject only the video page's visibility event. Leave the real
        // loopback connection, Media3 player and startup timers running.
        final row = PixelRuntime.lastOpen!;
        final switching = interruption == 'switch';
        for (var i = 0; i < 200; i++) {
          if (switching ? row.probeMs != null : player.state.playing) break;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        controller.onVideoLifecycle(AppLifecycleState.inactive);
        try {
          reply?.complete();
          if (switching) {
            // Hold focus away across the 2 s deadline even if an intermediate
            // poll was deferred. The pending reply must still be reusable.
            final remaining = 2020 - row.probeMs!;
            if (remaining > 0) await Future<void>.delayed(Duration(milliseconds: remaining));
          }
          for (var i = 0; i < 200 && row.deferredChecks == 0; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          if (row.deferredChecks != 1 || row.triggerMs != null ||
              row.reopens != 0 || renewals != (switching ? 1 : 0) ||
              (switching && replyValid != true)) {
            throw StateError('Unexpected inactive $interruption reply=$replyValid renewals=$renewals ${row.summary}');
          }
        } finally {
          controller.onVideoLifecycle(AppLifecycleState.resumed);
        }
      }
      for (var n = 0; n < 155; n++) {
        if (served.length == 3 && player.state.position.inMilliseconds >= start.inMilliseconds + 500 &&
            PixelRuntime.lastOpen?.advanced == true) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (renewals != (warm ? 1 : 0) ||
          !player.state.hasFrame || served.length != 3 || player.state.position.inMilliseconds < start.inMilliseconds + 500 ||
          PixelRuntime.lastOpen?.advanced != true || PixelRuntime.lastOpen?.reopens != 1 ||
          player.current.last.start != start || controller.startupFailed.value) {
        throw StateError('Startup failed $interruption renewals=$renewals reply=$replyValid '
            'start=${player.current.last.start} failed=${controller.startupFailed.value} '
            '$served ${player.state.position} ${PixelRuntime.playbackIssue} ${PixelRuntime.lastOpen?.summary}');
      }
      final report = PixelRuntime.lastOpen!;
      if (report.triggerMs == null || (!warm &&
          (report.triggerMs! < 2000 || report.triggerMs! >= 5000))) {
        throw StateError('Unexpected automatic recovery time ${report.recovery}');
      }
      if (warm && !early && report.triggerMs! >= 3500) {
        throw StateError('Explicit HTTP refusal missed fast recovery ${report.summary}');
      }
      if (early && (report.probeMs == null || report.probeMs! < 1500 ||
          report.probeMs! >= 2000 || report.triggerMs! < 2000 ||
          report.triggerMs! >= 2500 || report.lookups != 1)) {
        throw StateError('Unexpected split recovery ${report.summary}');
      }
      if (interruption != 'none') {
        debugPrint('PiliPixelSmoke deferred startup PASS phase=$interruption '
            'deferred=${report.deferredChecks} renewals=$renewals reopens=${report.reopens} '
            'triggerMs=${report.triggerMs} position=${player.state.position.inMilliseconds}');
      }
      debugPrint('PiliPixelSmoke HTTP startup recovery PASS early=$early probeMs=${report.probeMs} path=$primary renewals=$renewals triggerMs=${report.triggerMs} recoveredMs=${watch.elapsedMilliseconds} start=${start.inMilliseconds} position=${player.state.position.inMilliseconds} error=${PixelRuntime.lastOpen?.primaryError}');
      await controller.pause();
    }
    if (!warm) {
      // Same media, resume position and 403 backup for both feeds. A slow
      // but playable original must survive without even contacting the backup.
      for (final feed in [PlayFeed.home, PlayFeed.following]) {
        final trial = trials[feed.name] = _SlowTrial();
        final served = trial.tracks;
        final main = NetworkSource(videoSource: '$origin/slow.mp4?trial=${feed.name}',
            audioSource: '$origin/slow.m4a?trial=${feed.name}');
        final alt = NetworkSource(videoSource: '$origin/bad-backup', audioSource: main.audioSource);
        trial.clock.start();
        await controller.setDataSource(main, startupFallback: alt,
          attempt: PlayAttempt(PixelRuntime.elapsed, false)..feed = feed,
          entry: PlayEntry.manual, earlyRenewal: true,
          freshTracks: (_, _) => Future.value(alt),
          seekTo: Duration.zero, width: 320, height: 180, duration: const Duration(seconds: 6));
        final player = controller.videoPlayerController!;
        final row = PixelRuntime.lastOpen!;
        for (var n = 0; n < 80; n++) {
          if (row.reopens != 0 || backupHits != 0 || controller.startupFailed.value ||
              (row.advanced && player.state.position.inMilliseconds >= 500)) break;
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        final position = player.state.position.inMilliseconds;
        final slowWaitMs = trial.delayed;
        debugPrint('PiliPixelSmoke trial ${feed.name} video=${trial.videoAt}/${trial.videoSent} '
            'audio=${trial.audioAt}/${trial.audioSent} check=${trial.clock.elapsedMilliseconds} '
            'growth=${row.firstGrowthMs} moved=${row.movedMs} trigger=${row.triggerMs}');
        if (!player.state.hasFrame || slowWaitMs < 1550 || !served.contains('/slow.mp4') ||
            !served.contains('/slow.m4a') || backupHits != 0 || row.triggerMs != null ||
            row.reopens != 0 || row.lookups != 0 || !row.advanced || position < 500 ||
            player.current.last.start != Duration.zero || controller.startupFailed.value) {
          throw StateError('Slow primary ${feed.name} delayMs=$slowWaitMs $served '
              'backupHits=$backupHits position=$position ${row.summary}');
        }
        debugPrint('PiliPixelSmoke slow primary PASS feed=${feed.name} delayMs=$slowWaitMs '
            'reopens=${row.reopens} lookups=${row.lookups} backupHits=$backupHits position=$position');
        await controller.pause();
      }
    }
  } finally {
    await fixture.close(force: true);
    overlay?.remove();
    await WidgetsBinding.instance.endOfFrame;
    controller.dispose();
  }
  final recovered = PlPlayerController.ensureInstance();
  try {
    if (!identical(PlPlayerController.ensureInstance(), recovered)) {
      throw StateError('Player not reused');
    }
    await recovered.setPlaybackSpeed(1.25);
  } finally {
    PlPlayerController.updatePlayCount();
  }
  if (PlPlayerController.instance != null) throw StateError('Unbalanced player ownership');
}

const _silence = 'AAAAHGZ0eXBNNEEgAAACAE00QSBpc29taXNvMgAABTJtb292AAAAbG12aGQAAAAAAAAAAAAAAAAAAAPoAAAXcAABAAABAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAAAEXXRyYWsAAABcdGtoZAAAAAMAAAAAAAAAAAAAAAEAAAAAAAAXcAAAAAAAAAAAAAAAAQEAAAAAAQAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAACRlZHRzAAAAHGVsc3QAAAAAAAAAAQAAF3AAAAQAAAEAAAAAA9VtZGlhAAAAIG1kaGQAAAAAAAAAAAAAAAAAAF3AAAI2gFXEAAAAAAAtaGRscgAAAAAAAAAAc291bgAAAAAAAAAAAAAAAFNvdW5kSGFuZGxlcgAAAAOAbWluZgAAABBzbWhkAAAAAAAAAAAAAAAkZGluZgAAABxkcmVmAAAAAAAAAAEAAAAMdXJsIAAAAAEAAANEc3RibAAAAGpzdHNkAAAAAAAAAAEAAABabXA0YQAAAAAAAAABAAAAAAAAAAAAAQAQAAAAAF3AAAAAAAA2ZXNkcwAAAAADgICAJQABAASAgIAXQBUAAAAAAH0AAAADBgWAgIAFEwhW5QAGgICAAQIAAAAgc3R0cwAAAAAAAAACAAAAjQAABAAAAAABAAACgAAAABxzdHNjAAAAAAAAAAEAAAABAAAAjgAAAAEAAAJMc3RzegAAAAAAAAAAAAAAjgAAABUAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAUc3RjbwAAAAAAAAABAAAFXgAAABpzZ3BkAQAAAHJvbGwAAAACAAAAAf//AAAAHHNiZ3AAAAAAcm9sbAAAAAEAAACOAAAAAQAAAGF1ZHRhAAAAWW1ldGEAAAAAAAAAIWhkbHIAAAAAAAAAAG1kaXJhcHBsAAAAAAAAAAAAAAAALGlsc3QAAAAkqXRvbwAAABxkYXRhAAAAAQAAAABMYXZmNjEuNy4xMDMAAAAIZnJlZQAAAlFtZGF03gIATGF2YzYxLjE5LjEwMQACMEAOARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAH';

const _clip = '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uuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvAAAAB0GaIDaAeMAAAAAHQZpANoB4wAAAAAdBmmA6gHjAAAAAB0GagDqAeMAAAAAHQZqgOoB4wAAAAAdBmsA6gHjAAAAAB0Ga4DqAeMAAAAAHQZsAOoB4wAAAAAdBmyA6gHjAAAAAB0GbQDqAeMAAAAAHQZtgOoB4wAAAAAdBm4A6gHjAAAAAB0GboDqAeMAAAAAHQZvAOoB4wAAAAAdBm+A6gHjAAAAAB0GaADqAeMAAAAAHQZogOoB4wAAAAAdBmkA6gHjAAAAAB0GaYDqAeMAAAAAHQZqAOoB4wAAAAAdBmqA6gHjAAAAAB0GawDqAeMAAAAAHQZrgOoB4wAAAAAdBmwA6gHjAAAAAB0GbIDqAeMAAAAAHQZtAOoB4wAAAAAdBm2A6gHjAAAAAB0GbgDqAeMAAAAAHQZugOoB4wAAAAAdBm8A6gHjAAAAAB0Gb4DqAeMAAAAAHQZoAOoB4wAAAAAdBmiA6gHjAAAAAB0GaQDqAeMAAAAAHQZpgOoB4wAAAAAdBmoA6gHjAAAAAB0GaoDqAeMAAAAAHQZrAOoB4wAAAAAdBmuA6gHjAAAAAB0GbADqAeMAAAAAHQZsgOoB4wAAAAAdBm0A6gHjAAAAAB0GbYDqAeMAAAAAHQZuAOoB4wAAAAAdBm6A6gHjAAAAAB0GbwDqAeMAAAAAHQZvgOoB4wAAAAAdBmgA6gHjAAAAAB0GaIDqAeMAAAAAHQZpAOoB4wAAAAAdBmmA6gHjAAAAAB0GagDqAeMAAAAAHQZqgOoB4wAAAAAdBmsA6gHjAAAAAB0Ga4DqAeMAAAAAHQZsAOoB4wAAAAAdBmyA6gHjAAAAAB0GbQDqAeMAAAAAHQZtgOoB4wAAAAAdBm4A6gHjAAAAAB0GboDqAeMAAAAAHQZvAOoB4wAAAAAdBm+A6gHjAAAAAB0GaADqAeMAAAAAHQZogOoB4wAAAAAdBmkA6gHjAAAAAB0GaYDqAeMAAAAAHQZqAOoB4wAAAAAdBmqA6gHjAAAAAB0GawDqAeMAAAAAHQZrgOoB4wA==';


// Remuxes of the same synthetic AVC sample. Served only inside the AVD.
Future<void> _formats() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final root = 'http://127.0.0.1:${server.port}';
  final paths = <String>{};
  server.listen((request) async {
    final path = request.uri.path;
    paths.add(path);
    final out = request.response;
    final (type, bytes) = switch (path) {
      '/live.m3u8' => ('application/vnd.apple.mpegurl', utf8.encode(
          '#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:6\n#EXT-X-MEDIA-SEQUENCE:1\n'
          '#EXTINF:6.0,\nsample.ts\n#EXT-X-ENDLIST\n')),
      '/resize.mp4' => ('video/mp4', base64Decode(_resizeClip)),
      '/sample.ts' => ('video/mp2t', gzip.decode(base64Decode(_ts))),
      '/live.flv' => ('video/x-flv', gzip.decode(base64Decode(_flv))),
      _ => ('video/mp4', base64Decode(_clip)),
    };
    out.headers.set('Content-Type', type);
    out.contentLength = bytes.length;
    out.add(bytes);
    await out.close();
  });
  final player = await m3.Player.create();
  try {
    // A paused open must present a frame on a resized producer, without a play.
    await player.open(m3.Media('$root/resize.mp4'), play: false);
    for (int n = 0; n < 50 && !player.state.hasFrame && !player.state.failed; n++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!player.state.hasFrame || player.state.failed || player.state.playing ||
        player.state.width != 640 || player.state.height != 360) {
      throw StateError('No paused preview after resizing output');
    }
    debugPrint('PiliPixelSmoke paused 640x360 preview PASS');
    final parts = [(url: '$root/first.mp4', ms: 6000), (url: '$root/next.mp4', ms: 6000)];
    for (final media in [
      m3.Media('$root/live.m3u8?token=test', live: true),
      m3.Media('$root/live.flv', live: true),
      m3.Media(parts.first.url, segments: parts, start: const Duration(seconds: 7)),
    ]) {
      final start = media.start?.inMilliseconds ?? 0;
      await player.open(media);
      bool advanced() => player.state.hasFrame &&
          player.state.position.inMilliseconds >= start + 250;
      for (int n = 0; n < 50 && !advanced() && !player.state.failed; n++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (!advanced() || player.state.failed) {
        throw StateError('Failed playback ${Uri.parse(media.uri).path} $paths '
          'frame=${player.state.hasFrame} pos=${player.state.position} failed=${player.state.failed}');
      }
      await player.pause();
    }
    if (!paths.containsAll(['/live.m3u8','/sample.ts','/live.flv','/next.mp4'])) {
      throw StateError('Missing Media3 format requests $paths');
    }
    debugPrint('PiliPixelSmoke HLS FLV multi-segment resume PASS');
  } finally {
    await player.dispose();
    await server.close(force: true);
  }
}
const _ts = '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';
const _flv = 'H4sIAAAAAAACA82TTWwbRRTHx5/xR5zY+TISVBopB6ho7F3bMUmqlRxKSQ8NqlRUidMy3p2Nl+xXdjf+qAqKgEMRUrkAh/ZSLoAQAokLCIkqBxC0Bz4OIAo9UA58CFEOcIFLeGs7gl2kd2btnZ15//dm5r3fzMOnz8VihJAsvGSGxNJk9MRJzrY2uc8eYj7LgCFPMuquy3zdtkjrrrFXqqerfoe0/PE43eH6VscnLW1vZCh0dZXbKswBoZy0yNie1Vxm8pHtvnHw5NBXsVWu6Cpp3TM25032hO3KbZdZapwkdc82ScHULbB1uevBfuIksSzWSEmxTQc22Db4yNuLk2LgDm+NdRXRdBoimeBWsIQbJ5OnWVdripUHKqJQJxlNN7inn4cNvTHeZFCUWAma+8fjctDEHtzPH9wm5S34fpNKP3Uh2SIkAamRdOKj3Osxkux8mv8EHJtZkjjMrRwbVfXRdOrg4Mytkz9/8MPNU+++fOxrenPxzm/9WrNBl6hiu5yK0HXrorBC6yIXV7VVEE5VwKG6eebkxlKDrp87QYdFAuGE7QwMrvm0Jgj1pZpQq4Ox4/vOWrXa6/Uqw4oazKrY7lY1WKXS8U0DfGwnAOmtUYW1mSIJ1OWaJFKVtw1b2ZaENfhRZjFj4PFgRE0uqTqj3m4begJ1vAG4Qyu7qiRWBHCBhpp6n6tyMFcQIQOELS6JTap0XNtkMoSK1He5YegeeKz0V1TFh46yY0Krcqaety0u1cRjokg15vmy423rDgSNJ9hxZFvTPB4E+R0XAjypSQ3b3mYdGMiHNpF6hq7wfwwCtdzhEopuwqEDB93yuWswcAJ724CjPZBHByjYENTGd5luwRTg6LLAZ3hkg6l6w0PuQG+bD0CWasuHXRkOpiTWqKdwiyu7wVzD+KAmLvc6QaUVSXE1arahEEEpYSDVGhWB7gTLS0KlCV0nmGf4ZX2puQodz+eO1KC6Iw8vIRS9AYR2JGF4pT7mF59dKz1/Ce7tF/uklX7kv8/7v7z1v/+/DTepDheuSMjZ4L7cO7o2ZGL9Mm3u9fehe/dIfi0it8LyXxH58bV/y7HNiLwXll+JyFfD8h8ReT8kxzci8ndh+UpYvkLC8p2ITENyYj0it8LySxE5nHfip4gczjt5PCKH806+EJHDeSe/j8jhvFPLkbKE8049F+Udlm9FeYfkdBXlnX4G5Z3+CuU9cRTlPfEkynvic5R3ZhHlnemhvDM3UN7ZIyjv7A7KO/shyjtXRnnntlHeuWso73wJ5Z3nKO/8eyjvyTzKe1JGeU++g/IupFDehcdQ3oU3Ud6FA5T31FmU99SrKO+pP1He05so7+mrKO/p31HexQ2Ud/Eyyrv4K8q7tI7yLr2I8i79iPKeOY7ynrmE8p65jfKeXUZ5z15Eec9+i/Keq6K8555Gec99ifKeP4rynr+A8p7/DOW9sIjyXuiivBeuo7zLRxDeqbFcjo/k4t8+rP4CQA0AAA==';
const _resizeClip = 'AAAAIGZ0eXBpc29tAAACAGlzb21pc28yYXZjMW1wNDEAAAOFbW9vdgAAAGxtdmhkAAAAAAAAAAAAAAAAAAAD6AAAB9AAAQAAAQAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgAAArB0cmFrAAAAXHRraGQAAAADAAAAAAAAAAAAAAABAAAAAAAAB9AAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAoAAAAFoAAAAAAAkZWR0cwAAABxlbHN0AAAAAAAAAAEAAAfQAAAAAAABAAAAAAIobWRpYQAAACBtZGhkAAAAAAAAAAAAAAAAAAAwAAAAYABVxAAAAAAALWhkbHIAAAAAAAAAAHZpZGUAAAAAAAAAAAAAAABWaWRlb0hhbmRsZXIAAAAB021pbmYAAAAUdm1oZAAAAAEAAAAAAAAAAAAAACRkaW5mAAAAHGRyZWYAAAAAAAAAAQAAAAx1cmwgAAAAAQAAAZNzdGJsAAAAu3N0c2QAAAAAAAAAAQAAAKthdmMxAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAoABaABIAAAASAAAAAAAAAABFUxhdmM2MS4xOS4xMDEgbGlieDI2NAAAAAAAAAAAAAAAGP//AAAAMWF2Y0MBQsAW/+EAGWdCwBbZAKAv+XARAAADAAEAAAMAGA8WLkgBAAVoy4PLIAAAABBwYXNwAAAAAQAAAAEAAAAUYnRydAAAAAAAABkYAAAAAAAAABhzdHRzAAAAAAAAAAEAAAAYAAAEAAAAABRzdHNzAAAAAAAAAAEAAAABAAAAHHN0c2MAAAAAAAAAAQAAAAEAAAAYAAAAAQAAAHRzdHN6AAAAAAAAAAAAAAAYAAAFSAAAAAsAAAAMAAAACwAAAAsAAAALAAAACwAAAAsAAAALAAAACwAAAAsAAAALAAAACwAAAAsAAAALAAAACwAAAAsAAAALAAAACwAAAAsAAAALAAAACwAAAAsAAAALAAAAFHN0Y28AAAAAAAAAAQAAA7UAAABhdWR0YQAAAFltZXRhAAAAAAAAACFoZGxyAAAAAAAAAABtZGlyYXBwbAAAAAAAAAAAAAAAACxpbHN0AAAAJKl0b28AAAAcZGF0YQAAAAEAAAAATGF2ZjYxLjcuMTAzAAAACGZyZWUAAAZObWRhdAAAAnIGBf//btxF6b3m2Ui3lizYINkj7u94MjY0IC0gY29yZSAxNjQgcjMxMDggMzFlMTlmOSAtIEguMjY0L01QRUctNCBBVkMgY29kZWMgLSBDb3B5bGVmdCAyMDAzLTIwMjMgLSBodHRwOi8vd3d3LnZpZGVvbGFuLm9yZy94MjY0Lmh0bWwgLSBvcHRpb25zOiBjYWJhYz0wIHJlZj0zIGRlYmxvY2s9MTowOjAgYW5hbHlzZT0weDE6MHgxMTEgbWU9aGV4IHN1Ym1lPTcgcHN5PTEgcHN5X3JkPTEuMDA6MC4wMCBtaXhlZF9yZWY9MSBtZV9yYW5nZT0xNiBjaHJvbWFfbWU9MSB0cmVsbGlzPTEgOHg4ZGN0PTAgY3FtPTAgZGVhZHpvbmU9MjEsMTEgZmFzdF9wc2tpcD0xIGNocm9tYV9xcF9vZmZzZXQ9LTIgdGhyZWFkcz0xMSBsb29rYWhlYWRfdGhyZWFkcz0xIHNsaWNlZF90aHJlYWRzPTAgbnI9MCBkZWNpbWF0ZT0xIGludGVybGFjZWQ9MCBibHVyYXlfY29tcGF0PTAgY29uc3RyYWluZWRfaW50cmE9MCBiZnJhbWVzPTAgd2VpZ2h0cD0wIGtleWludD0yNTAga2V5aW50X21pbj0xMiBzY2VuZWN1dD00MCBpbnRyYV9yZWZyZXNoPTAgcmNfbG9va2FoZWFkPTQwIHJjPWNyZiBtYnRyZWU9MSBjcmY9MjMuMCBxY29tcD0wLjYwIHFwbWluPTAgcXBtYXg9NjkgcXBzdGVwPTQgaXBfcmF0aW89MS40MCBhcT0xOjEuMDAAgAAAAs5liIQO8RigACS/HAAEBSOAAI1cnJycnJycnJycnJycnJycnJycnJycnJycnJycnJycnJycnJycnJyddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddeAAAAB0GaOB3gDmYAAAAIQZpUB3gDmYAAAAAHQZpgO8AczAAAAAdBmoA7wBzMAAAAB0GaoDvAHMwAAAAHQZrAO8AczAAAAAdBmuA7wBzMAAAAB0GbADvAHMwAAAAHQZsgO8AczAAAAAdBm0A7wBzMAAAAB0GbYDvAHMwAAAAHQZuAO8AczAAAAAdBm6A7wBzMAAAAB0GbwDvAHMwAAAAHQZvgO8AczAAAAAdBmgA7wBzMAAAAB0GaIDvAHMwAAAAHQZpAO8AczAAAAAdBmmA7wBzMAAAAB0GagDvAHMwAAAAHQZqgO8AczAAAAAdBmsA3wBzMAAAAB0Ga4DPAHMw=';
