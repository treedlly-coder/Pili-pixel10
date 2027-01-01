import 'dart:async';
import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:io';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/dynamics/result.dart' show DynamicArchiveModel, DynamicItemModel;
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models_new/history/history.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/heart_beat_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/playback_resume.dart';
import 'package:PiliPlus/services/audio_session.dart';
import 'package:PiliPlus/services/service_locator.dart' show audioSessionHandler;
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:PiliPlus/utils/pixel_playback.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:PiliPlus/plugin/pl_player/media3_player.dart';

class _VideoAccount extends Fake implements LoginAccount {
  @override
  int get mid => 1;
  @override
  bool get isLogin => true;
}

class _Focus extends Fake implements AudioSessionHandler {
  final pending = Completer<bool>();
  int requests = 0, releases = 0;
  @override
  Future<bool> setActive(bool active) {
    if (!active) {
      releases++;
      return Future.value(true);
    }
    return ++requests == 1 ? pending.future : Future.value(true);
  }
}

class _Player extends Fake implements Player {
  @override
  bool get disposed => false;
  @override
  Future<bool> setCaptions(String? source, {bool secondary = false, bool Function()? stillCurrent}) async => true;
  @override
  final state = PlayerState();
  @override
  final current = <Media>[];
  final completions = StreamController<bool>.broadcast(sync: true);
  final positions = StreamController<Duration>.broadcast(sync: true);
  final errors = StreamController<String>.broadcast(sync: true);
  final buffers = StreamController<Duration>.broadcast(sync: true);
  final opened = Completer<void>();
  int opens = 0;
  int plays = 0;
  bool rejectOpen = false;

  @override
  Future<void> pause({bool synchronized = true}) async {
    state.playing = false;
  }

  @override
  Future<void> play({bool synchronized = true}) async {
    plays++;
    state.playing = true;
  }
  Completer<void>? openGate;
  set nativePosition(Duration? value) => state.nativePosition = value;
  final seeks = <Duration>[];

  @override
  late final stream = PlayerStream(
    completed: completions.stream,
    position: positions.stream,
    buffer: buffers.stream,
    error: errors.stream,
  );

  @override
  Future<void> open(
    Media playable, {
    bool play = true,
    bool synchronized = true,
  }) async {
    opens++;
    if (rejectOpen) throw StateError('unavailable prepared URL');
    current
      ..clear()
      ..add(playable);
    nativePosition = null;
    state.failed = false;
    state.failedTrack = null;
    state.position = Duration.zero;
    state.duration = const Duration(hours: 2);
    if (!opened.isCompleted) opened.complete();
    await openGate?.future;
  }

  @override
  void setPicture(String property, int value) {}

  @override
  void setAudioDelay(int ms) {}

  @override
  Future<void> seek(Duration position, {bool synchronized = true}) async {
    // 与依赖一致：seek 完成不代表原生位置已更新。
    seeks.add(position);
  }

  void emit(Duration position) {
    nativePosition = state.position = position;
    positions.add(position);
  }
}

class _BlockController extends GetxController with BlockMixin {
  _BlockController(this.controller, this.resume, this.player);
  final PlPlayerController controller;
  final PlaybackResume resume;
  @override
  final _Player player;
  @override
  BlockConfigMixin get blockConfig => controller;
  @override
  bool get canAutoSkip => !controller.processing && !resume.hasUserTarget;
  @override
  bool get autoPlay => false;
  @override
  bool get preInitPlayer => true;
  @override
  bool get isUgc => true;
  @override
  int get timeLength => 7200000;
  @override
  int get currPosInMilliseconds => player.state.position.inMilliseconds;
  @override
  Future<void> seekTo(Duration duration, {bool userInitiated = true}) =>
      controller.seekTo(duration, userInitiated: userInitiated);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const history = Duration(seconds: 3347);
  late Directory directory;
  final reportedProgress = <int>[];
  final requestedPaths = <String>[];
  Completer<Map<String, Object>>? playInfoResponse;
  Completer<void>? playInfoRequested;
  const playUrlData = {
    'quality': 64,
    'timelength': 7200000,
    'last_play_time': 900000,
    'last_play_cid': 1,
    'accept_quality': [64],
    'support_formats': [
      {
        'quality': 64,
        'codecs': ['avc1'],
      },
    ],
    'dash': {
      'video': [
        {
          'id': 64,
          'baseUrl': 'https://fixture.bilivideo.com/video',
          'codecs': 'avc1',
          'width': 1280,
          'height': 720,
        },
      ],
    },
  };

  List<int>? audioIds;
  // Signed standard mirror first, followed by two edge-only addresses.
  // No network calls or real user URLs. Both DASH tracks have the same shape.
  String? mirrorRevision;
  List<String> mixedRoutes(String track, String revision) => [
    'https://upos-sz-mirrorcoso1.bilivideo.com/upgcxcode/$track.m4s'
        '?os=mcdn&trid=sample&uparams=os%2Ctrid&upsig=$revision%2F%2B',
    'https://a.edge.mountaintoys.cn:4483/upgcxcode/$track.m4s?os=mcdn&sche=lr',
    'https://b.edge.mountaintoys.cn:8082/v1/resource/upgcxcode/$track.m4s'
        '?os=mcdn&uparams=trid%2Cos&sche=rspull',
  ];
  Map<String, dynamic> mixedTrack(int id, String name, String codec) {
    final urls = mixedRoutes(name, mirrorRevision!);
    return {'id': id, 'codecs': codec, 'base_url': urls.first,
      'backup_url': urls.skip(1).toList()};
  }
  List<String>? retryUrls;
  String retryCodec = 'avc1';
  setUpAll(() async {
    directory = await Directory('.dart_tool').createTemp('resume-flow-');
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.video = await Hive.openBox('video');
    GStorage.localCache = await Hive.openBox('localCache');
    await GStorage.setting.put(SettingBoxKey.showSeekPreview, false);
    Request();
    Request.dio.interceptors
      ..clear()
      ..add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            requestedPaths.add(options.path);
            if (options.path == Api.heartBeat) {
              reportedProgress.add((options.data as Map)['played_time'] as int);
            }
            Object data = const {'b_3': 'test', 'b_4': 'test'};
            if (options.path == Api.playInfo) {
              if (playInfoRequested?.isCompleted == false)
                playInfoRequested!.complete();
              data = await playInfoResponse!.future;
            } else if (VideoType.values.any(
              (type) => type.api == options.path,
            )) {
              data = options.path == VideoType.ugc.api
                  ? (audioIds == null ? playUrlData : jsonDecode(jsonEncode({
                      ...playUrlData,
                      'dash': {
                        ...(playUrlData['dash'] as Map<String, dynamic>),
                        'audio': [
                          for (final id in audioIds!)
                            {'id': id, 'baseUrl': 'https://a.bilivideo.com/$id',
                              'codecs': 'mp4a.40.2'},
                        ],
                      },
                    })))
                  : const {
                      'video_info': playUrlData,
                      'watch_progress': {'current_watch_progress': 900000},
                    };
            }
            if (options.path == VideoType.ugc.api && retryUrls != null) {
              data = jsonDecode(jsonEncode({
                ...playUrlData,
                'dash': {
                  'video': [
                    {'id': 64, 'codecs': retryCodec, 'width': 1280, 'height': 720,
                      'baseUrl': retryUrls!.first, 'backupUrl': retryUrls!.skip(1).toList()},
                    if (audioIds != null)
                      {'id': 64, 'codecs': 'avc1', 'width': 1280, 'height': 720,
                        'baseUrl': 'https://a.bilivideo.com/v?sig=first'},
                  ],
                  if (audioIds != null) 'audio': [
                    for (final id in audioIds!)
                      {'id': id, 'baseUrl': 'https://a.bilivideo.com/$id', 'codecs': 'mp4a.40.2'},
                  ],
                },
              }));
            }
            if (options.path == VideoType.ugc.api && mirrorRevision != null) {
              data = jsonDecode(jsonEncode({
                ...playUrlData,
                'dash': {
                  'video': [
                    {...mixedTrack(64, 'video', 'avc1'), 'width': 1280, 'height': 720},
                  ],
                  'audio': [mixedTrack(30232, 'audio', 'mp4a.40.2')],
                },
              }));
            }
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {'code': 0, 'data': data},
              ),
            );
          },
        ),
      );
  });
  setUp(() {
    mirrorRevision = null;
    audioIds = null;
    retryUrls = null;
    retryCodec = 'avc1';
    reportedProgress.clear();
    requestedPaths.clear();
    playInfoResponse = Completer<Map<String, Object>>();
    playInfoRequested = Completer<void>();
  });
  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<void> mount(WidgetTester tester) => tester.pumpWidget(
    GetMaterialApp(
      builder: FlutterSmartDialog.init(),
      home: const Scaffold(body: SizedBox()),
    ),
  );

  Future<void> open(PlPlayerController controller, PlaybackResume resume) =>
      controller.setDataSource(
        NetworkSource(videoSource: 'test://video', audioSource: null),
        playbackResume: resume,
        seekTo: resume.pendingTarget,
        autoplay: false,
        bvid: 'BV1test',
        cid: 1,
      );

  VideoDetailController videoPage(VideoType type, {int? progress}) {
    Accounts.accountMode[AccountType.video.index] = _VideoAccount();
    final page = VideoDetailController()
      ..args = {'progress': ?progress}
      ..bvid = 'BV1test'
      ..aid = 1
      ..cid = 1.obs
      ..heroTag = 'history-test'
      ..videoType = type
      ..isVertical = false.obs
      ..minVideoHeight = 360
      ..maxVideoHeight = 720;
    PlPlayerController.setPlayCallBack(
      null,
      playOwner: (tag: page.heroTag, type: null),
    );
    return page;
  }

  for (final type in VideoType.values) {
    for (final entry in {53: 53000, 0: 0, -1: 0}.entries) {
      test(
        'history $type progress ${entry.key} has priority over both accounts',
        () async {
          final progress = HistoryItemModel(
            history: History(cid: 1),
            progress: entry.key,
          ).playbackProgress;
          expect(progress, entry.value);
          final page = videoPage(type, progress: progress);
          await page.queryVideoUrl(reinitializePlayer: false);
          // 历史入口不等待额外进度查询，显式 0 也不能被当作缺省值。
          expect(playInfoResponse!.isCompleted, isFalse);
          expect(page.defaultST, Duration(milliseconds: entry.value));
          playInfoResponse!.complete({
            'last_play_time': 3347000,
            'last_play_cid': 1,
          });
          await page.queryVideoUrl(fromReset: true, reinitializePlayer: false);
          expect(page.defaultST, Duration(milliseconds: entry.value));
          expect(
            requestedPaths.where((path) => path == Api.playInfo),
            hasLength(1),
          );
        },
      );
    }
  }

  test('a cover tap during lookup is accepted once, then discarded when leaving', () async {
    final page = videoPage(VideoType.ugc)..autoPlay = false;
    final pending = page.queryVideoUrl();
    await playInfoRequested!.future;
    await Future<void>.delayed(Duration.zero);
    expect(page.queueCoverTap(100), isTrue);
    expect(page.queueCoverTap(101), isFalse);
    expect(page.autoPlay, isFalse);
    page.leavePlayback();
    PlPlayerController.releaseOwner(page.heroTag);
    playInfoResponse!.complete({'last_play_time': 0, 'last_play_cid': 1});
    await pending;
    expect(page.autoPlay, isFalse);
    expect(page.isQuerying, isFalse);
    expect(page.queueCoverTap(102), isFalse);
    expect(requestedPaths.where((p) => p == VideoType.ugc.api), hasLength(1));
  });

  test('manual renewal bypasses the episode cache and skips history', () async {
    final page = videoPage(VideoType.ugc, progress: 0);
    playInfoResponse!.complete({'last_play_time': 0, 'last_play_cid': 1});
    await page.queryVideoUrl(reinitializePlayer: false);
    // At explicit zero, the initial page does not await playInfo. Wait for
    // its interception before measuring requests from the separate renewal.
    await playInfoRequested!.future;
    expect(requestedPaths.where((p) => p == Api.playInfo), hasLength(1));
    requestedPaths.clear();
    final previous = NetworkSource(videoSource: 'https://old.bilivideo.com/v', audioSource: null);
    final resolved = await page.refreshStartupTracks(previous, () => true);
    expect(resolved?.videoSource, 'https://fixture.bilivideo.com/video');
    expect(requestedPaths.where((p) => p == VideoType.ugc.api), hasLength(1));
    expect(requestedPaths, isNot(contains(Api.playInfo)));
    expect(await page.refreshStartupTracks(previous, () => false), isNull);
    expect(requestedPaths.where((p) => p == VideoType.ugc.api), hasLength(1));
    PlPlayerController.releaseOwner(page.heroTag);
  });

  test('8301 mixed CDN preserves signed DASH video and audio on open and V03', () async {
    final page = videoPage(VideoType.ugc, progress: 0);
    try {
      mirrorRevision = 'first';
      playInfoResponse!.complete({'last_play_time': 0, 'last_play_cid': 1});
      await page.queryVideoUrl(reinitializePlayer: false);
      await playInfoRequested!.future;
      final active = NetworkSource(videoSource: page.videoUrl!, audioSource: page.audioUrl);
      final urls = mixedRoutes('video', 'first');
      final summary = trackSummary(active.videoSource, urls, 1000);
      for (final manual in [false, true]) {
        mirrorRevision = manual ? 'manual' : 'auto';
        final revision = mirrorRevision!;
        String result = 'none';
        final next = await page.refreshStartupTracks(active, () => true, manual: manual,
            diagnosed: (reason, v, a) => result = '$reason video=$v audio=$a');
        final uri = Uri.parse(active.videoSource);
        debugPrint('CDN regression manual=$manual $summary port=${uri.port} '
            'edgePath=${uri.path.startsWith("/v1/resource/")} $result');
        expect(next?.videoSource, mixedRoutes('video', revision).first, reason: result);
        expect(next?.audioSource, mixedRoutes('audio', revision).first);
      }
      expect(active.videoSource, urls.first);
      expect(active.audioSource, mixedRoutes('audio', 'first').first);
    } finally {
      PlPlayerController.releaseOwner(page.heroTag);
    }
  });

  test('real split playurl parser prefers exact audio then a capped fallback', () async {
    final page = videoPage(VideoType.ugc, progress: 0);
    playInfoResponse!.complete({'last_play_time': 0, 'last_play_cid': 1});
    await page.queryVideoUrl(reinitializePlayer: false);
    await playInfoRequested!.future;
    page.currentAudioQa = AudioQuality.k132;
    final old = NetworkSource(videoSource: 'https://old.bilivideo.com/v',
        audioSource: 'https://old.bilivideo.com/a');
    audioIds = [30280, 30216, 30232];
    final exact = await page.refreshStartupTracks(old, () => true);
    expect(exact?.audioSource, 'https://a.bilivideo.com/30232');
    audioIds = [30280, 30216];
    final lower = await page.refreshStartupTracks(old, () => true);
    expect(lower?.audioSource, 'https://a.bilivideo.com/30216');
    audioIds = [30280];
    expect(await page.refreshStartupTracks(old, () => true), isNull);
    PlPlayerController.releaseOwner(page.heroTag);
  });

  test('V03 uses the third signed route and rejects an exhausted pair', () async {
    final page = videoPage(VideoType.ugc, progress: 0);
    playInfoResponse!.complete({'last_play_time': 0, 'last_play_cid': 1});
    await page.queryVideoUrl(reinitializePlayer: false);
    await playInfoRequested!.future;
    const a = 'https://a.bilivideo.com/v?sig=first';
    const b = 'https://b.bilivideo.com/v?sig=second';
    const c = 'https://c.bilivideo.com/v?sig=third%2Ftest';
    final routes = StartupTrackHistory()..opened(a, null)..opened(b, null);
    final current = NetworkSource(videoSource: b, audioSource: null);
    retryUrls = [a, b, c];
    final next = await page.refreshStartupTracks(current, () => true,
        history: routes, manual: true);
    expect(next?.videoSource, c);
    retryUrls = [a, b];
    String? reason;
    expect(await page.refreshStartupTracks(current, () => true,
        history: routes, manual: true, diagnosed: (label, v, a) => reason = label), isNull);
    expect(reason, '已试尽');
    page.preferCodecs = [VideoDecodeFormatType.AVC, VideoDecodeFormatType.HEVC];
    retryCodec = 'hev1.1.6.L120';
    retryUrls = [c];
    expect(await page.refreshStartupTracks(current, () => true, history: routes), isNull);
    final manual = await page.refreshStartupTracks(current, () => true,
        history: routes, manual: true, diagnosed: (label, v, a) => reason = label);
    expect(manual?.videoSource, c);
    expect(reason, '换编码');
    page.currentAudioQa = AudioQuality.k132;
    audioIds = [30232, 30216];
    const sound = 'https://a.bilivideo.com/30232';
    routes.opened(a, sound, failedTrack: '视频');
    final recovered = await page.refreshStartupTracks(
        NetworkSource(videoSource: b, audioSource: sound), () => true,
        history: routes, manual: true, currentFailure: () => '音频');
    expect(recovered?.videoSource, c);
    expect(recovered?.audioSource, 'https://a.bilivideo.com/30216');
    PlPlayerController.releaseOwner(page.heroTag);
  });

  test('ordinary entry requests both APIs in parallel and uses the recording progress', () async {
    final page = videoPage(VideoType.ugc);
    final query = page.queryVideoUrl(reinitializePlayer: false);
    await playInfoRequested!.future;
    // HTTP 拦截器在 playInfo 尚未返回时已收到播放地址请求。
    await Future<void>.delayed(Duration.zero);
    expect(requestedPaths, contains(VideoType.ugc.api));
    playInfoResponse!.complete({'last_play_time': 3347000, 'last_play_cid': 1});
    await query;
    expect(page.defaultST, history);
  });

  testWidgets('deferred snapshot work follows all publication frame callbacks', (tester) async {
    final order = <String>[];
    tester.binding.addPostFrameCallback((_) => order.add('visible'));
    PixelRuntime.afterFrame(() => order.add('write'));
    tester.binding.addPostFrameCallback((_) => order.add('end'));
    await tester.pump();
    expect(order, ['visible', 'end']);
    // A frame alone does not advance FakeAsync's timer queue.
    await tester.pump(const Duration(milliseconds: 1));
    expect(order, ['visible', 'end', 'write']);
  });

  test('a delayed manual selection wins EOF, failure releases EOF once', () async {
    final page = videoPage(VideoType.ugc);
    var ends = 0;
    void complete() => ends++;
    final first = page.chooseEpisode(true);
    expect(page.deferNaturalEnd(complete), isTrue);
    final second = page.chooseEpisode(true);
    page.releaseChoice(first);
    expect(ends, 0);
    expect(page.acceptEpisode(second), isTrue);
    page.releaseChoice(second);
    expect(ends, 0);
    final failed = page.chooseEpisode(true);
    expect(page.deferNaturalEnd(complete), isTrue);
    expect(page.deferNaturalEnd(complete), isTrue);
    page.releaseChoice(failed);
    page.releaseChoice(failed);
    expect(ends, 1);
    final leaving = page.chooseEpisode(true);
    expect(page.deferNaturalEnd(complete), isTrue);
    page.leavePlayback();
    page.releaseChoice(leaving);
    expect(ends, 1);
    PlPlayerController.releaseOwner(page.heroTag);
  });

  testWidgets('cellular quality reload is limited to one open on the current episode', (tester) async {
    await mount(tester);
    final player = _Player();
    var wifi = true;
    var denied = 0;
    final ctr = PlPlayerController.forTesting(player, wifiCheck: () async => wifi);
    PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'quality', type: null));
    Future<void> load(int cid, PlayEntry entry) => ctr.setDataSource(
      NetworkSource(videoSource: 'test://video/$cid/${entry.name}', audioSource: null),
      sourceValid: () => true, needsWifi: () => true, onBlocked: () => denied++,
      entry: entry, autoplay: false, bvid: 'BV1test', cid: cid,
    );
    await load(1, PlayEntry.automatic);
    wifi = false;
    await load(1, PlayEntry.quality);
    expect(player.opens, 2);
    expect(denied, 0);
    expect(player.current.single.uri, contains('quality'));
    await ctr.refreshPlayer();
    expect(denied, 1);
    await load(2, PlayEntry.quality);
    expect(denied, 2);
    expect(player.opens, 2);
    expect(ctr.dataStatus.value, DataStatus.none);
    PlPlayerController.releaseOwner('quality');
    await tester.pump(const Duration(seconds: 1));
    await player.positions.close();
    await player.completions.close();
  });

  testWidgets('interrupting the pending network check leaves no player error', (tester) async {
    await mount(tester);
    final player = _Player();
    final network = Completer<bool?>();
    var checking = false;
    final ctr = PlPlayerController.forTesting(player, wifiCheck: () {
      checking = true;
      return network.future;
    });
    PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'pause', type: null));
    final row = PlayAttempt(1, false);
    final loading = ctr.setDataSource(
      NetworkSource(videoSource: 'test://pending', audioSource: null),
      sourceValid: () => true, needsWifi: () => true, attempt: row,
      autoplay: false, bvid: 'BV1test', cid: 3,
    );
    await tester.pump();
    expect(checking, isTrue);
    await ctr.pause();
    network.complete(true);
    await loading;
    expect(player.opens, 0);
    expect(row.result, PlayOutcome.abandoned);
    expect(ctr.dataStatus.value, DataStatus.none);
    PlPlayerController.releaseOwner('pause');
    await tester.pump(const Duration(seconds: 1));
    await player.positions.close();
    await player.completions.close();
  });

  for (final action in ['success', 'manual', 'pause', 'seek', 'leave', 'hidden', 'again',
      'replace', 'motion', 'timeout', 'api failure', 'wifi', 'from start']) {
    testWidgets('renew split startup without a backup: $action', (tester) async {
      await mount(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final player = _Player();
      var wifi = true;
      final ctr = PlPlayerController.forTesting(player, wifiCheck: () async => wifi);
      PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'fresh', type: null));
      final gate = Completer<NetworkSource?>();
      var count = 0;
      const start = Duration(seconds: 2);
      final replacement = NetworkSource(videoSource: 'https://new.bilivideo.com/v?sig=hidden',
          audioSource: 'https://new.bilivideo.com/a');
      await ctr.setDataSource(
        NetworkSource(videoSource: 'https://a.bilivideo.com/oldV',
            audioSource: 'https://a.bilivideo.com/oldA'),
        sourceValid: () => true, needsWifi: () => action == 'wifi',
        freshTracks: (old, current) async {
          count++;
          if (action == 'api failure') throw StateError('secret');
          if (action == 'manual' || action == 'from start') {
            if (count == 1) return null;
          }
          return gate.future;
        },
        autoplay: false, bvid: 'BV1test', cid: 1, seekTo: start,
        playbackResume: PlaybackResume(start),
      );
      await ctr.play();
      await tester.pump(const Duration(milliseconds: 3499));
      expect(count, 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(count, 1);
      expect(player.opens, 1);
      switch (action) {
        case 'pause': await ctr.pause();
        case 'seek': await ctr.seekTo(const Duration(seconds: 5));
        case 'leave': PlPlayerController.releaseOwner('fresh');
        case 'hidden': ctr.interruptStartupLookup();
        case 'replace': ctr.beginEpisodeChange();
        case 'motion':
          player.emit(start);
          player.emit(start + const Duration(seconds: 1));
        case 'wifi': wifi = false;
        case 'timeout': await tester.pump(const Duration(seconds: 13));
        case 'manual':
        case 'from start':
          expect(ctr.startupFailed.value, isTrue);
          unawaited(action == 'manual' ? ctr.refreshPlayer() : ctr.restartFromBeginning());
          unawaited(ctr.refreshPlayer());
          expect(count, 2);
      }
      gate.complete(replacement);
      await tester.pump();
      if (action == 'wifi') {
        expect(ctr.fetchingTracks.value, isFalse);
        expect(ctr.startupFailed.value, isFalse);
        expect(PixelRuntime.lastOpen?.refresh, contains('Wi-Fi'));
      }
      if (action == 'pause' || action == 'hidden') {
        expect(ctr.startupFailed.value, isTrue);
        expect(ctr.fetchingTracks.value, isFalse);
      }
      if (action == 'again') {
        expect(player.opens, 2);
        await tester.pump(const Duration(seconds: 9));
        expect(ctr.startupFailed.value, isTrue);
        await ctr.refreshPlayer();
        expect(count, 2);
        expect(player.opens, 3);
        await ctr.pause();
        PlPlayerController.releaseOwner('fresh');
        await player.positions.close();
        await player.completions.close();
        return;
      }
      final success = ['manual', 'from start', 'success'].contains(action);
      expect(player.opens, success ? 2 : 1);
      if (success) {
        expect(player.current.single.uri, contains('new.bilivideo.com/v'));
        expect(player.current.single.audio, contains('new.bilivideo.com/a'));
        expect(player.current.single.start, action == 'from start' ? Duration.zero : start);
        expect(ctr.fetchingTracks.value, isFalse);
        expect(PixelRuntime.lastOpen?.summary, isNot(contains('hidden')));
      }
      if (action == 'api failure' || action == 'timeout') {
        expect(ctr.startupFailed.value, isTrue);
        expect(PixelRuntime.lastOpen?.summary, isNot(contains('secret')));
      }
      await tester.pump(const Duration(seconds: 20));
      expect(player.opens, success ? 2 : 1);
      expect(count, action == 'manual' || action == 'from start' ? 2 : 1);
      PlPlayerController.releaseOwner('fresh');
      await player.positions.close();
      await player.completions.close();
    });
  }

  for (final mode in ['silent', 'same', 'failed', 'growing', 'late buffer', 'buffer pause', 'buffer success',
      'moving', 'motion', 'pause', 'seek', 'replace', 'network', 'handoff', 'next episode']) {
    testWidgets('manual split early address: $mode', (tester) async {
      await mount(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final player = _Player();
      final ctr = PlPlayerController.forTesting(player);
      PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'split', type: null));
      const start = Duration(seconds: 2);
      final old = NetworkSource(videoSource: 'https://video.test/v',
          audioSource: 'https://a-${mode.replaceAll(' ', '')}.test/audio');
      final other = NetworkSource(videoSource: old.videoSource,
          audioSource: 'https://b-${mode.replaceAll(' ', '')}.test/audio');
      final response = Completer<NetworkSource?>();
      var requests = 0;
      await ctr.setDataSource(old, autoplay: false, sourceValid: () => true,
        entry: PlayEntry.manual, earlyRenewal: true, bvid: 'BV1test', cid: 1,
        seekTo: start, playbackResume: PlaybackResume(start),
        freshTracks: (active, current) async {
          requests++;
          return response.future;
        });
      await ctr.play();
      void grow() {
        player.state.buffer = const Duration(seconds: 3);
        player.buffers.add(player.state.buffer);
      }
      void advance() {
        player.emit(start);
        player.emit(const Duration(milliseconds: 2300));
      }
      if (mode == 'growing') grow();
      if (mode == 'moving') advance();
      final network = mode == 'network';
      if (network) {
        player.errors.add('failed to open');
        player.errors.add('TLS handshake failed');
      }
      await tester.pump(Duration(milliseconds: network ? 1199 : 1499));
      expect(requests, 0);
      await tester.pump(const Duration(milliseconds: 1));
      final skip = mode == 'growing' || mode == 'moving';
      expect(requests, skip ? 0 : 1);
      expect(player.opens, 1);
      if (network) expect(PixelRuntime.lastOpen?.trigger, '明确网络错误');
      if (mode == 'motion') advance();
      if (mode == 'pause') await ctr.pause();
      if (mode == 'seek') await ctr.seekTo(const Duration(seconds: 9));
      if (mode == 'replace') ctr.beginEpisodeChange();
      final protected = ['late buffer', 'buffer pause', 'buffer success'].contains(mode);
      if (protected) {
        await tester.pump(const Duration(seconds: 2));
        expect(ctr.fetchingTracks.value, isTrue);
        grow();
      }
      if (mode == 'handoff') player.openGate = Completer<void>();
      response.complete(mode == 'same' ? old : mode == 'failed' ? null : other);
      await tester.pump();
      if (!network) {
        await tester.pump(const Duration(milliseconds: 499));
        expect(player.opens, 1);
        await tester.pump(const Duration(milliseconds: 1));
      }
      if (mode == 'handoff') {
        player.errors.add('TLS handshake failed');
        player.openGate!.complete();
        await tester.pump();
        expect(PixelRuntime.lastOpen?.handoffError, 'TLS');
        expect(PixelRuntime.lastOpen?.retryError, isNull);
      }
      final fast = ['silent', 'network', 'handoff', 'next episode'].contains(mode);
      expect(player.opens, fast ? 2 : 1);
      if (fast) {
        expect(player.current.single.audio, contains(other.audioSource!));
        expect(player.current.single.start, start);
        if (!network) expect(PixelRuntime.lastOpen?.triggerMs, 2000);
      }
      if (mode == 'same' || mode == 'failed') {
        await tester.pump(const Duration(milliseconds: 1500));
        expect(player.opens, mode == 'same' ? 2 : 1);
        expect(ctr.startupFailed.value, mode == 'failed');
      }
      if (protected) {
        expect(PixelRuntime.lastOpen?.refresh, contains('缓冲恢复'));
        expect(ctr.fetchingTracks.value, isFalse);
        if (mode == 'buffer pause') await ctr.pause();
        if (mode == 'buffer success') advance();
        await tester.pump(const Duration(milliseconds: 7499));
        expect(player.opens, 1);
        await tester.pump(const Duration(milliseconds: 1));
        expect(player.opens, mode == 'late buffer' ? 2 : 1);
        expect(ctr.startupFailed.value, isFalse);
        if (mode == 'late buffer') {
          expect(player.current.single.audio, contains(other.audioSource!));
          expect(PixelRuntime.lastOpen?.lookups, 1);
          expect(PixelRuntime.lastOpen?.reopens, 1);
          advance();
        }
      }
      if (mode == 'next episode') {
        advance();
        // A successful fallback in the previous episode must not override
        // the next episode's primary source, even with the same host pair.
        await ctr.setDataSource(old, startupFallback: other, autoplay: false,
            bvid: 'BV1test', cid: 2);
        expect(player.current.single.audio, contains(old.audioSource!));
        expect(player.current.single.audio, isNot(contains(other.audioSource!)));
      }
      expect(requests, skip ? 0 : mode == 'failed' ? 2 : 1);
      expect(ctr.fetchingTracks.value, isFalse);
      await ctr.pause();
      PlPlayerController.releaseOwner('split');
      // Finish the resume toast and verify that no late callback restarts playback.
      final opened = player.opens;
      await tester.pump(const Duration(seconds: 4));
      expect(player.opens, opened);
      expect(requests, skip ? 0 : mode == 'failed' ? 2 : 1);
      await player.errors.close();
      await player.buffers.close();
      await player.positions.close();
      await player.completions.close();
    });
  }

  test('following never substitutes P1 for a missing requested part', () {
    final pages = [{'cid': 71, 'page': 1}, {'cid': 72, 'page': 2}];
    expect(SearchHttp.selectPage(pages, strictPart: true)?.cid, 71);
    expect(SearchHttp.selectPage(pages, strictPart: true, part: 2)?.cid, 72);
    expect(SearchHttp.selectPage(pages, strictPart: true, part: 3), isNull);
    expect(SearchHttp.selectPage(pages.reversed.toList(), strictPart: true), isNull);
    expect(SearchHttp.selectPage(pages, part: 3)?.cid, 71);
  });

  test('archive CID belongs to the item and ambiguous metadata falls back', () {
    DynamicArchiveModel parse(Map<String, dynamic> data) => DynamicArchiveModel.fromJson(data);
    expect(parse({'cid': '71'}).cid, 71);
    expect(parse({'aid': 2, 'player_args': {'aid': 2, 'cid': 71}}).cid, 71);
    expect(parse({'aid': 2, 'player_args': {'aid': 3, 'cid': 71}}).cid, isNull);
    expect(parse({'cid': 71, 'player_args': {'cid': 72}}).cid, isNull);
    expect(parse({'aid': 2}).bvid, isNull);
    expect(parse({'bvid': 'BV1', 'player_args': {'bvid': 'BV2', 'cid': 71}}).cid, isNull);
    expect(parse({'player_args': {'cid': 72, 'page': 2}}).cid, isNull);
    expect(parse({'cid': 71, 'dimension': {'width': '1280', 'height': 720, 'rotate': 1}})
        .dimension?.isVertical, isTrue);
    expect(parse({'cid': 71, 'dimension': {'width': 0, 'height': 720}}).dimension, isNull);
  });

  for (final feed in [PlayFeed.home, PlayFeed.following]) {
    for (final mode in ['backup', 'new signature', 'probe missed']) {
      testWidgets('slow primary survives a bad alternative: ${feed.name} $mode', (tester) async {
        await mount(tester);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        final player = _Player();
        final ctr = PlPlayerController.forTesting(player);
        PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'slow', type: null));
        final primary = NetworkSource(videoSource: 'https://slow.test/video?sig=1',
            audioSource: 'https://sound.test/audio');
        final alternative = NetworkSource(
            videoSource: mode == 'backup' ? 'https://denied.test/video' : 'https://slow.test/video?sig=2',
            audioSource: primary.audioSource);
        var lookups = 0;
        try {
          await ctr.setDataSource(primary, autoplay: false, bvid: 'BVslow', cid: 40,
            attempt: PlayAttempt(0, false)..feed = feed,
            entry: PlayEntry.manual, earlyRenewal: true, sourceValid: () => true,
            startupFallback: mode == 'backup' ? alternative : null,
            freshTracks: (source, current) async {
              lookups++;
              return mode == 'probe missed' ? null : alternative;
            });
          await ctr.play();
          final report = PixelRuntime.lastOpen!;
          // The first connection is good. A destructive reopen would fail.
          player.rejectOpen = true;
          final firstData = mode == 'probe missed' ? 2100 : 1600;
          await tester.pump(Duration(milliseconds: firstData));
          expect(player.opens, 1);
          expect(lookups, mode == 'backup' ? 0 : 1);
          expect(report.triggerMs, isNull);
          expect(ctr.startupFailed.value, isFalse);
          player.state.buffer = const Duration(seconds: 1);
          player.buffers.add(player.state.buffer);
          player.emit(const Duration(milliseconds: 80));
          await tester.pump(const Duration(milliseconds: 510));
          player.emit(const Duration(milliseconds: 590));
          await tester.pump(const Duration(seconds: 12));
          expect(report.advanced, isTrue);
          expect(report.reopens, 0);
          expect(player.opens, 1);
          expect(ctr.startupFailed.value, isFalse);
        } finally {
          await ctr.pause();
          PlPlayerController.releaseOwner('slow');
          await player.errors.close();
          await player.buffers.close();
          await player.positions.close();
          await player.completions.close();
        }
      });
    }
  }

  for (final mode in ['quick', 'no change', 'failed probe', 'expired probe', 'timeout', 'cancel',
      'motion', 'backup', 'wrong backup', 'no backup error', 'buffer recovers', 'reload taps']) {
    testWidgets('following opening: $mode', (tester) async {
      await mount(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final player = _Player();
      final ctr = PlPlayerController.forTesting(player);
      PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'follow', type: null));
      final main = NetworkSource(videoSource: 'https://${mode.length}.test/video',
          audioSource: 'https://old.test/audio');
      final spare = NetworkSource(videoSource: 'https://spare.test/video',
          audioSource: main.audioSource);
      final other = NetworkSource(videoSource: main.videoSource,
          audioSource: 'https://fresh.test/audio');
      final deferred = Completer<NetworkSource?>();
      final hasSpare = mode == 'backup' || mode == 'wrong backup';
      var calls = 0;
      await ctr.setDataSource(main, autoplay: false, bvid: 'BVa', cid: 1,
        attempt: PlayAttempt(0, false)..feed = PlayFeed.following,
        entry: PlayEntry.manual, earlyRenewal: true, sourceValid: () => true,
        startupFallback: hasSpare ? spare : null,
        freshTracks: (source, current) async {
          calls++;
          if (mode == 'failed probe' && calls == 1) throw StateError('offline');
          if (mode == 'expired probe' && calls == 1) {
            return NetworkSource(videoSource: main.videoSource,
                audioSource: 'https://expired.test/audio?deadline=1');
          }
          if (mode == 'timeout' && calls == 1) return deferred.future;
          return mode == 'no change' ? main : other;
        });
      await ctr.play();
      if (mode == 'wrong backup' || mode == 'no backup error') {
        player.state.failedTrack = '音频';
        player.errors.add('HTTP 403');
        await tester.pump(Duration(milliseconds: hasSpare ? 499 : 1199));
        expect(calls, 0);
        expect(player.opens, 1);
        await tester.pump(const Duration(milliseconds: 1));
        expect(player.opens, 2);
        expect(calls, 1);
        expect(PixelRuntime.lastOpen?.trackHint, '音频');
      } else {
        await tester.pump(const Duration(milliseconds: 1499));
        expect(calls, 0);
        await tester.pump(const Duration(milliseconds: 1));
        expect(calls, hasSpare ? 0 : 1);
        if (mode == 'reload taps') {
          await ctr.refreshPlayer();
          await ctr.refreshPlayer();
        }
        if (mode == 'cancel') await ctr.pause();
        if (mode == 'motion') {
          player.emit(const Duration(milliseconds: 100));
          player.emit(const Duration(milliseconds: 430));
        }
        if (mode == 'buffer recovers') {
          player.state.buffer = const Duration(seconds: 1);
          player.buffers.add(player.state.buffer);
        }
        await tester.pump(const Duration(milliseconds: 499));
        expect(player.opens, 1);
        await tester.pump(const Duration(milliseconds: 1));
        final fast = ['quick', 'backup', 'reload taps'].contains(mode);
        expect(player.opens, fast ? 2 : 1);
        if (fast) expect(PixelRuntime.lastOpen?.triggerMs, 2000);
        await tester.pump(const Duration(milliseconds: 1499));
        expect(player.opens, fast ? 2 : 1);
        await tester.pump(const Duration(milliseconds: 1));
        if (mode == 'timeout') {
          // The probe started at 1500 ms and expires at 4500 ms. Only then
          // may a foreground lookup replace it. Late results are ignored.
          await tester.pump(const Duration(milliseconds: 999));
          expect(calls, 1);
          expect(player.opens, 1);
          await tester.pump(const Duration(milliseconds: 1));
          expect(calls, 2);
          deferred.complete(main);
          await tester.pump();
        }
        final skipped = ['cancel', 'motion', 'buffer recovers'].contains(mode);
        expect(player.opens, skipped ? 1 : 2);
        if (!skipped && !fast) expect(PixelRuntime.lastOpen?.triggerMs, 3500);
        expect(calls, hasSpare ? 0 :
            ['failed probe', 'expired probe', 'timeout'].contains(mode) ? 2 : 1);
      }
      if (player.opens == 2 && mode != 'no change') {
        // Renewal can change just one signed track. Verify both full addresses,
        // including preservation of the unaffected track.
        final expected = mode == 'backup' ? spare : other;
        expect(player.current.single.uri, expected.videoSource);
        expect(player.current.single.audio, expected.audioSource);
      }
      await ctr.pause();
      PlPlayerController.releaseOwner('follow');
      final before = player.opens;
      await tester.pump(const Duration(seconds: 15));
      expect(player.opens, before);
      await player.errors.close();
      await player.buffers.close();
      await player.positions.close();
      await player.completions.close();
    });
  }

  for (final mode in ['before', 'probe', 'switch', 'spare', 'growth', 'advanced',
      'reply', 'stale reply', 'paused reply', 'hidden reply',
      'pause', 'episode', 'owner', 'account', 'background', 'home', 'retry']) {
    testWidgets('interrupted startup timer: $mode', (tester) async {
      await mount(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final player = _Player();
      final ctr = PlPlayerController.forTesting(player);
      PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'watch', type: null));
      final home = mode == 'home';
      final spare = mode == 'spare';
      final main = NetworkSource(videoSource: 'https://$mode.test/v',
          audioSource: 'https://$mode.test/a');
      final next = NetworkSource(videoSource: 'https://fresh-$mode.test/v',
          audioSource: main.audioSource);
      var valid = true;
      var lookups = 0;
      final reply = mode.endsWith('reply') ? Completer<void>() : null;
      bool? accepted;
      final observations = <(AppLifecycleState?, bool)>[];
      void lifecycle(AppLifecycleState state) {
        tester.binding.handleAppLifecycleStateChanged(state);
        ctr.onVideoLifecycle(state);
      }
      try {
        await ctr.setDataSource(main, autoplay: false, bvid: 'BV1test', cid: 1,
          attempt: PlayAttempt(0, false)..feed = home ? PlayFeed.home : PlayFeed.following,
          entry: PlayEntry.manual, earlyRenewal: true, sourceValid: () => valid,
          startupFallback: spare ? next : null,
          freshTracks: (source, current) async {
            // Timer callbacks run inside pump and the player catches fetch errors.
            // Assert in the test body, never inside the asynchronous request.
            observations.add((tester.binding.lifecycleState, current()));
            lookups++;
            if (reply != null && lookups == 1) {
              await reply.future;
              accepted = current();
              if (accepted != true) return null;
            }
            return next;
          });
        await ctr.play();
        final report = PixelRuntime.lastOpen!;
        final atSwitch = mode == 'switch' || mode == 'growth' || spare || reply != null;
        final second = mode == 'retry';
        if (second) {
          await tester.pump(const Duration(milliseconds: 1500));
          await tester.pump(const Duration(milliseconds: 500));
          expect(player.opens, 2);
        }
        final due = second ? 8000 : atSwitch ? 2000 : 1500;
        await tester.pump(Duration(milliseconds: due - 50));
        lifecycle(AppLifecycleState.inactive);
        final before = lookups;
        if (mode == 'before') {
          await tester.pump(const Duration(milliseconds: 25));
          lifecycle(AppLifecycleState.resumed);
          expect(lookups, 0);
          await tester.pump(const Duration(milliseconds: 25));
          expect(lookups, 1);
          expect(report.deferredChecks, 0);
          return;
        }
        await tester.pump(const Duration(milliseconds: 250));
        expect(report.deferredChecks, 1);
        expect(lookups, before);
        expect(player.opens, second ? 2 : 1);
        expect(ctr.startupFailed.value, isFalse);
        if (mode == 'pause' || mode == 'paused reply') await ctr.pause();
        if (mode == 'episode') ctr.beginEpisodeChange();
        if (mode == 'owner') PlPlayerController.releaseOwner('watch');
        if (mode == 'account' || mode == 'stale reply') valid = false;
        if (mode == 'background' || mode == 'hidden reply') {
          lifecycle(AppLifecycleState.hidden);
          lifecycle(AppLifecycleState.paused);
          lifecycle(AppLifecycleState.hidden);
          lifecycle(AppLifecycleState.inactive);
        }
        if (reply != null) {
          expect(lookups, 1);
          reply.complete();
          await tester.pump();
          expect(accepted, mode == 'reply');
          expect(player.opens, 1);
          expect(report.triggerMs, isNull);
        }
        if (mode == 'advanced') {
          player.emit(const Duration(milliseconds: 100));
          player.emit(const Duration(milliseconds: 400));
        }
        if (mode == 'growth') {
          player.state.buffer = const Duration(seconds: 1);
          player.buffers.add(player.state.buffer);
        }
        lifecycle(AppLifecycleState.resumed);
        ctr.onVideoLifecycle(AppLifecycleState.resumed);
        await tester.pump();
        if (second) {
          expect(ctr.startupFailed.value, isTrue);
          expect(player.opens, 2);
          expect(lookups, 1);
        } else if (mode == 'probe' || home) {
          expect(lookups, 1);
          expect(player.opens, 1);
          await ctr.refreshPlayer();
          await tester.pump(const Duration(milliseconds: 499));
          expect(player.opens, 1);
          await tester.pump(const Duration(milliseconds: 1));
          expect(player.opens, 2);
          expect(lookups, 1);
        } else if (mode == 'switch' || spare || mode == 'reply') {
          expect(player.opens, 2);
          expect(lookups, spare ? 0 : 1);
        } else if (mode == 'growth') {
          await tester.pump(const Duration(seconds: 2));
          expect(lookups, 1);
          expect(player.opens, 1);
          player.emit(const Duration(milliseconds: 100));
          player.emit(const Duration(milliseconds: 400));
          expect(report.advanced, isTrue);
        } else {
          await tester.pump(const Duration(seconds: 12));
          expect(lookups, reply == null ? 0 : 1);
          expect(player.opens, 1);
          expect(ctr.startupFailed.value, isFalse);
        }
      } finally {
        if (tester.binding.lifecycleState != AppLifecycleState.resumed) {
          lifecycle(AppLifecycleState.resumed);
        }
        await ctr.pause();
        PlPlayerController.releaseOwner('watch');
        await player.errors.close();
        await player.buffers.close();
        await player.positions.close();
        await player.completions.close();
        expect(observations, everyElement((AppLifecycleState.resumed, true)));
      }
    });
  }

  for (final phase in ['open', 'focus', 'replaced']) {
    testWidgets('background pause during a committed V03 reload: $phase', (tester) async {
      await mount(tester);
      final player = _Player();
      final ctr = PlPlayerController.forTesting(player);
      final prior = audioSessionHandler;
      final focus = phase == 'focus' ? _Focus() : null;
      final gate = Completer<void>();
      final synced = <NetworkSource>[];
      final fresh = NetworkSource(videoSource: 'https://fresh.test/v', audioSource: null);
      var calls = 0;
      void lifecycle(AppLifecycleState state) {
        tester.binding.handleAppLifecycleStateChanged(state);
        ctr.onVideoLifecycle(state);
      }
      lifecycle(AppLifecycleState.resumed);
      PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'reload', type: null));
      try {
        await ctr.setDataSource(
          NetworkSource(videoSource: 'https://old.test/v', audioSource: null),
          autoplay: false, sourceValid: () => true,
          entry: PlayEntry.manual, attempt: PlayAttempt(0, false)..feed = PlayFeed.following,
          onFreshOpen: synced.add,
          freshTracks: (old, current) async => ++calls == 1 ? fresh : null,
        );
        await ctr.play();
        if (focus == null) {
          player.openGate = gate;
        } else {
          audioSessionHandler = focus;
        }
        await tester.pump(const Duration(milliseconds: 3500));
        expect(ctr.fetchingTracks.value, isTrue);
        expect(player.opens, 2);
        if (focus != null) expect(focus.requests, 1);
        lifecycle(AppLifecycleState.inactive);
        lifecycle(AppLifecycleState.hidden);
        // Mirror the two actions in the player view on a real background transition.
        ctr.interruptStartupLookup();
        await ctr.pause();
        lifecycle(AppLifecycleState.paused);
        expect(ctr.startupFailed.value, isTrue);
        if (phase == 'replaced') ctr.beginEpisodeChange();
        gate.complete();
        focus?.pending.complete(true);
        await tester.pump();
        lifecycle(AppLifecycleState.hidden);
        lifecycle(AppLifecycleState.inactive);
        lifecycle(AppLifecycleState.resumed);
        await tester.pump(const Duration(seconds: 1));
        expect(player.plays, 1);
        expect(calls, 1);
        if (phase == 'replaced') {
          expect(synced, isEmpty);
          expect(ctr.startupHistory.length, 0);
          return;
        }
        expect(synced, [fresh]);
        expect(ctr.startupFailed.value, isTrue);
        await ctr.refreshPlayer();
        expect(ctr.startupFailed.value, isFalse);
        expect(player.plays, 2);
        expect(player.opens, 2);
        expect(calls, 1);
        if (focus != null) expect(focus.requests, 2);
      } finally {
        audioSessionHandler = prior;
        lifecycle(AppLifecycleState.resumed);
        await ctr.pause();
        PlPlayerController.releaseOwner('reload');
        await player.errors.close();
        await player.buffers.close();
        await player.positions.close();
        await player.completions.close();
      }
    });
  }

  for (final phase in ['wifi', 'open', 'focus', 'pause']) {
    testWidgets('loss of visibility during backup $phase', (tester) async {
      await mount(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final player = _Player();
      final check = Completer<bool?>();
      final opening = Completer<void>();
      final oldSession = audioSessionHandler;
      final focus = phase == 'focus' ? _Focus() : null;
      var checks = 0;
      final ctr = PlPlayerController.forTesting(player, wifiCheck: () async {
        if (++checks == 1) return true;
        return check.future;
      });
      PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'backup', type: null));
      try {
        var requests = 0;
        final synced = <NetworkSource>[];
        final backup = NetworkSource(videoSource: 'https://new-$phase.test/video', audioSource: null);
        await ctr.setDataSource(
          NetworkSource(videoSource: 'https://old-$phase.test/video', audioSource: null),
          autoplay: false, sourceValid: () => true, needsWifi: () => phase == 'wifi',
          entry: PlayEntry.manual, attempt: PlayAttempt(0, false)..feed = PlayFeed.following,
          startupFallback: backup,
          onFreshOpen: synced.add,
          freshTracks: (old, current) async { requests++; return backup; },
        );
        await ctr.play();
        if (focus != null) {
          audioSessionHandler = focus;
        } else if (phase != 'wifi') {
          player.openGate = opening;
        }
        await tester.pump(const Duration(milliseconds: 2000));
        if (phase == 'wifi') expect(checks, 2);
        if (focus != null) expect(focus.requests, 1);
        expect(player.opens, phase == 'wifi' ? 1 : 2);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        ctr.onVideoLifecycle(AppLifecycleState.inactive);
        if (phase == 'pause') await ctr.pause();
        check.complete(true);
        opening.complete();
        focus?.pending.complete(true);
        await tester.pump();
        if (phase == 'open' || focus != null) expect(synced, [backup]);
        if (focus != null) expect(focus.releases, 1);
        expect(player.plays, 1);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        ctr.onVideoLifecycle(AppLifecycleState.resumed);
        await tester.pump(const Duration(seconds: 2));
        expect(ctr.startupFailed.value, phase != 'pause');
        expect(requests, 0);
        expect(player.plays, 1);
        expect(player.opens, phase == 'wifi' ? 1 : 2);
        if (phase != 'pause') {
          expect(PixelRuntime.lastOpen?.refresh, contains('手动恢复'));
          await ctr.refreshPlayer();
          expect(requests, phase == 'wifi' ? 1 : 0);
          expect(ctr.startupFailed.value, isFalse);
          expect(player.opens, 2);
          expect(player.plays, 2);
          expect(synced, [backup]);
          if (focus != null) expect(focus.requests, 2);
        }
      } finally {
        audioSessionHandler = oldSession;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await ctr.pause();
        PlPlayerController.releaseOwner('backup');
        await player.errors.close();
        await player.buffers.close();
        await player.positions.close();
        await player.completions.close();
      }
    });
  }

  testWidgets('a hung first open ends with an error, late completion cannot play', (tester) async {
    await mount(tester);
    final player = _Player()..openGate = Completer<void>();
    final ctr = PlPlayerController.forTesting(player);
    PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'hang', type: null));
    final row = PlayAttempt(0, false);
    final loading = ctr.setDataSource(NetworkSource(videoSource: 'https://a.test/hang',
        audioSource: null), attempt: row, sourceValid: () => true, autoplay: false);
    await tester.pump();
    expect(player.opens, 1);
    await tester.pump(const Duration(seconds: 8));
    await loading;
    expect(ctr.dataStatus.value, DataStatus.error);
    expect(row.result, PlayOutcome.failed);
    player.openGate!.complete();
    await tester.pumpAndSettle();
    expect(player.state.playing, isFalse);
    expect(ctr.processing, isFalse);
    PlPlayerController.releaseOwner('hang');
    unawaited(SmartDialog.dismiss(status: SmartStatus.allToast));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    await player.positions.close();
    await player.completions.close();
  });

  for (final (phase, failure, issue) in [
    ('watchdog', 'unsupported size or frame rate', '仅支持最高 1080p60，请选择较低画质'),
    ('retry', 'unsupported HDR', '仅支持 SDR 画面'),
    ('lookup', 'MediaCodec decoder failed', '硬件解码'),
    ('handoff', 'AudioTrack output failed', '音频输出'),
    ('focus', 'failed to open protected file', '媒体打开失败'),
  ]) {
    testWidgets('terminal playback failure cancels startup during $phase', (tester) async {
      await mount(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final player = _Player();
      final ctr = PlPlayerController.forTesting(player);
      PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'terminal', type: null));
      final prior = audioSessionHandler;
      final focus = phase == 'focus' ? _Focus() : null;
      final lookup = Completer<void>();
      final fallback = NetworkSource(videoSource: 'https://spare.test/v', audioSource: null);
      final row = PlayAttempt(0, false)..feed = PlayFeed.home;
      bool? accepted;
      try {
        await ctr.setDataSource(
          NetworkSource(videoSource: 'https://main.test/v', audioSource: null),
          startupFallback: phase == 'lookup' ? null : fallback,
          autoplay: false, sourceValid: () => true, attempt: row,
          earlyRenewal: phase == 'lookup',
          freshTracks: (_, current) async {
            await lookup.future;
            accepted = current();
            return fallback;
          },
        );
        if (focus != null) audioSessionHandler = focus;
        final playing = ctr.play();
        await tester.pump();
        final report = PixelRuntime.lastOpen!;
        if (phase == 'retry') player.errors.add('HTTP 403');
        if (phase == 'lookup') {
          await tester.pump(const Duration(milliseconds: 1500));
          expect(report.lookups, 1);
        }
        if (phase == 'handoff') {
          player.openGate = Completer<void>();
          await tester.pump(const Duration(seconds: 2));
          expect(player.opens, 2);
        }
        if (focus != null) expect(focus.requests, 1);
        player.state
          ..failed = true
          ..playing = false;
        player.errors.add(failure);
        lookup.complete();
        player.openGate?.complete();
        focus?.pending.complete(true);
        await playing;
        await tester.pump();
        if (phase == 'lookup') expect(accepted, isFalse);
        if (focus != null) expect(focus.releases, 1);
        expect(ctr.playerStatus.isPaused, isTrue);
        expect(ctr.isBuffering.value, isFalse);
        expect(ctr.fetchingTracks.value, isFalse);
        expect(row.result, PlayOutcome.failed);
        expect(row.failureDetail, contains(issue));
        expect(PixelRuntime.playbackIssue, issue);
        // Advance past the watchdog, delayed error retry and lookup deadline.
        await tester.pump(const Duration(seconds: 13));
        expect(player.opens, phase == 'handoff' ? 2 : 1);
        expect(player.plays, phase == 'focus' ? 0 : 1);
        expect(report.lookups, phase == 'lookup' ? 1 : 0);
        if (phase != 'handoff') expect(report.triggerMs, isNull);
        expect(ctr.startupFailed.value, isFalse);
      } finally {
        audioSessionHandler = prior;
        await ctr.pause();
        PlPlayerController.releaseOwner('terminal');
        unawaited(SmartDialog.dismiss(status: SmartStatus.allToast));
        await tester.pumpAndSettle();
        await player.errors.close();
        await player.buffers.close();
        await player.positions.close();
        await player.completions.close();
      }
    });
  }

  testWidgets('terminal network error after progress reopens at current position once', (tester) async {
    await mount(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final player = _Player();
    final ctr = PlPlayerController.forTesting(player);
    PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'network', type: null));
    try {
      await ctr.setDataSource(
        NetworkSource(videoSource: 'https://main.test/v', audioSource: null),
        autoplay: false, sourceValid: () => true,
      );
      await ctr.play();
      player.emit(const Duration(milliseconds: 100));
      player.emit(const Duration(seconds: 8));
      player.state
        ..failed = true
        ..playing = false
        ..buffer = const Duration(seconds: 12);
      player.errors.add('network connection failed');
      await tester.pump(const Duration(milliseconds: 2999));
      expect(player.opens, 1);
      await tester.pump(const Duration(milliseconds: 1));
      expect(player.opens, 2);
      expect(player.current.single.start, const Duration(seconds: 8));
      expect(player.state.failed, isFalse);
      await ctr.pause();
      player.state.failed = true;
      player.errors.add('network connection failed');
      await tester.pump(const Duration(seconds: 4));
      expect(player.opens, 2);
      await ctr.onDoubleTapCenter();
      expect(player.opens, 3);
    } finally {
      await ctr.pause();
      PlPlayerController.releaseOwner('network');
      unawaited(SmartDialog.dismiss(status: SmartStatus.allToast));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      await player.errors.close();
      await player.buffers.close();
      await player.positions.close();
      await player.completions.close();
    }
  });

  for (final mode in ['TLS', 'read', 'progress', 'pause', 'grow']) {
    testWidgets('startup error timer: $mode', (tester) async {
      await mount(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final player = _Player();
      final ctr = PlPlayerController.forTesting(player);
      PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'early', type: null));
      await ctr.setDataSource(
        NetworkSource(videoSource: 'https://main.test/v', audioSource: null),
        startupFallback: NetworkSource(videoSource: 'https://spare.test/v', audioSource: null),
        autoplay: false, bvid: 'BV1test', cid: 1,
      );
      await ctr.play();
      player.errors.add('demux invalid data');
      if (mode != 'read') player.errors.add('TLS handshake failed');
      await tester.pump(Duration(milliseconds: mode == 'read' ? 1199 : 499));
      expect(player.opens, 1);
      if (mode == 'pause') await ctr.pause();
      if (mode == 'progress') {
        player.emit(const Duration(milliseconds: 100));
        player.emit(const Duration(milliseconds: 400));
      }
      if (mode == 'grow') {
        player.state.buffer = const Duration(milliseconds: 500);
        player.buffers.add(player.state.buffer);
      }
      await tester.pump(const Duration(milliseconds: 1));
      final retry = mode == 'TLS' || mode == 'read';
      expect(player.opens, retry ? 2 : 1);
      if (retry) {
        expect(PixelRuntime.lastOpen?.trigger,
            mode == 'TLS' ? '明确网络错误' : '打开或读取错误');
        player.errors.add('TLS handshake failed');
      }
      await tester.pump(const Duration(seconds: 2));
      expect(player.opens, retry ? 2 : 1);
      expect(ctr.startupFailed.value, isFalse);
      await ctr.pause();
      PlPlayerController.releaseOwner('early');
      await player.errors.close();
      await player.buffers.close();
      await player.positions.close();
      await player.completions.close();
    });
  }

  for (final action in ['stuck', 'advance', 'pause', 'seek', 'leave', 'replaced', 'wifi', 'recovered']) {
    testWidgets('silent zero startup: $action', (tester) async {
      await mount(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final player = _Player();
      var wifi = true;
      var valid = true;
      var blocked = 0;
      final ctr = PlPlayerController.forTesting(player, wifiCheck: () async => wifi);
      PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'zero', type: null));
      await ctr.setDataSource(
        NetworkSource(videoSource: 'https://a.bilivideo.com/video', audioSource: 'https://a.bilivideo.com/audio'),
        startupFallback: NetworkSource(videoSource: 'https://b.bilivideo.com/video', audioSource: 'https://c.bilivideo.com/audio'),
        sourceValid: () => valid, needsWifi: () => action == 'wifi',
        onBlocked: () => blocked++, autoplay: false, bvid: 'BV1test', cid: 1,
      );
      await ctr.play();
      await tester.pump(const Duration(milliseconds: 1999));
      expect(player.opens, 1);
      switch (action) {
        case 'advance':
          player.emit(const Duration(milliseconds: 100));
          player.emit(const Duration(milliseconds: 500));
        case 'pause': await ctr.pause();
        case 'seek': await ctr.seekTo(const Duration(seconds: 5));
        case 'leave': PlPlayerController.releaseOwner('zero');
        case 'replaced': valid = false;
        case 'wifi': wifi = false;
      }
      await tester.pump(const Duration(milliseconds: 1));
      final retry = action == 'stuck' || action == 'recovered';
      if (retry) {
        expect(player.current.single.uri, contains('b.bilivideo.com/video'));
        expect(player.current.single.audio, contains('c.bilivideo.com/audio'));
      }
      if (action == 'recovered') {
        player.emit(const Duration(milliseconds: 100));
        player.emit(const Duration(milliseconds: 500));
      }
      await tester.pump(const Duration(seconds: 9));
      expect(ctr.startupFailed.value, action == 'stuck');
      await tester.pump(const Duration(seconds: 20));
      expect(player.opens, retry ? 2 : 1);
      expect(blocked, action == 'wifi' ? 1 : 0);
      PlPlayerController.releaseOwner('zero');
      await player.positions.close();
      await player.completions.close();
    });
  }

  for (final action in ['no sample', 'fixed', 'moving', 'restart', 'paused', 'long resume']) {
    testWidgets('saved position startup: $action', (tester) async {
      await mount(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final player = _Player();
      final ctr = PlPlayerController.forTesting(player);
      PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'saved', type: null));
      final start = Duration(seconds: action == 'long resume' ? 3347 : 2);
      final resume = PlaybackResume(start);
      final row = PlayAttempt(0, false);
      await ctr.setDataSource(
        NetworkSource(videoSource: 'https://a.bilivideo.com/test', audioSource: null),
        startupFallback: NetworkSource(videoSource: 'https://b.bilivideo.com/test', audioSource: null),
        seekTo: start, playbackResume: resume, attempt: row, autoplay: false,
        bvid: 'BV1test', cid: 1,
      );
      await ctr.play();
      if (action != 'no sample' && action != 'restart') {
        player.emit(start);
        player.emit(start);
      }
      if (action == 'moving') player.emit(start + const Duration(milliseconds: 400));
      if (action == 'paused') await ctr.pause();
      await tester.pump(const Duration(seconds: 8));
      final retry = action != 'moving' && action != 'paused';
      expect(player.opens, retry ? 2 : 1);
      expect(PixelRuntime.lastOpen?.reopens, retry ? 1 : 0);
      if (retry) {
        expect(player.current.single.start, start);
        expect(player.current.single.uri, contains('b.bilivideo.com'));
      }
      await tester.pump(const Duration(seconds: 9));
      expect(ctr.startupFailed.value, retry);
      if (retry) expect(row.result, PlayOutcome.failed);
      if (action == 'restart') {
        await ctr.restartFromBeginning();
        expect(player.current.single.start, Duration.zero);
        expect(resume.pendingTarget, isNull);
        expect(player.opens, 3);
        player.emit(const Duration(milliseconds: 100));
        player.emit(const Duration(milliseconds: 500));
      }
      await ctr.pause();
      PlPlayerController.releaseOwner('saved');
      await player.positions.close();
      await player.completions.close();
    });
  }

  testWidgets('an expired prepared source requests a fresh address once', (tester) async {
    await mount(tester);
    final player = _Player()..rejectOpen = true;
    final ctr = PlPlayerController.forTesting(player);
    PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'renew', type: null));
    final row = PlayAttempt(1, true)..prepared = true;
    final requests = <bool>[];
    await ctr.setDataSource(
      NetworkSource(videoSource: 'test://expired', audioSource: null),
      sourceValid: () => true, needsWifi: () => false, attempt: row,
      renewPrepared: (current) async {
        requests.add(current());
        player.rejectOpen = false;
        await ctr.setDataSource(
          NetworkSource(videoSource: 'test://fresh', audioSource: null),
          sourceValid: () => true, needsWifi: () => false, attempt: row,
          autoplay: false, bvid: 'BV1test', cid: 2,
        );
      },
      autoplay: true, bvid: 'BV1test', cid: 2,
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 5));
    expect(requests, [true]);
    expect(row.renewed, isTrue);
    expect(player.opens, 2);
    expect(player.current.single.uri, contains('fresh'));
    expect(ctr.dataStatus.value, DataStatus.loaded);
    unawaited(SmartDialog.dismiss(status: SmartStatus.allToast));
    await tester.pumpAndSettle();
    PlPlayerController.releaseOwner('renew');
    await tester.pump(const Duration(seconds: 1));
    await player.positions.close();
    await player.completions.close();
  });

  testWidgets('background following cards cannot pass the route guard', (tester) async {
    await mount(tester);
    final item = DynamicItemModel.fromJson({
      'type': 'DYNAMIC_TYPE_AV',
      'modules': <String, dynamic>{
        'module_dynamic': <String, dynamic>{
          'major': <String, dynamic>{
            'archive': <String, dynamic>{'aid': 123456, 'cid': 71},
          },
        },
      },
    });
    var checks = 0;
    Future<void> openCard() => PageUtils.pushDynDetail(item, fromFollowing: true,
        stillVisible: () { checks++; return false; });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await openCard();
    expect(checks, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await openCard();
    expect(checks, 1);
  });

  for (final mode in ['following', 'home', 'custom']) {
    testWidgets('preinit split probe and real motion: $mode', (tester) async {
      await mount(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final player = _Player();
      final ctr = PlPlayerController.forTesting(player);
      PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'pre', type: null));
      var calls = 0;
      await ctr.setDataSource(NetworkSource(videoSource: 'https://pre.test/v',
          audioSource: 'https://pre.test/a'), autoplay: false,
        sourceValid: () => true, freshTracks: (old, current) async {
          calls++;
          return NetworkSource(videoSource: 'https://pre.test/fresh', audioSource: old.audioSource);
        });
      await tester.pump(const Duration(seconds: 2));
      expect(calls, 0);
      final row = PlayAttempt(0, false)
        ..feed = mode == 'home' ? PlayFeed.home : PlayFeed.following
        ..initialized = true;
      await ctr.playInitialized(row, earlyRenewal: mode != 'custom');
      expect(row.result, isNull);
      await tester.pump(const Duration(milliseconds: 1499));
      expect(calls, 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(calls, mode == 'custom' ? 0 : 1);
      expect(player.opens, 1);
      player.emit(const Duration(milliseconds: 100));
      expect(row.result, isNull);
      player.emit(const Duration(milliseconds: 360));
      expect(row.result, PlayOutcome.ready);
      await tester.pump(const Duration(seconds: 3));
      expect(player.opens, 1);
      await ctr.pause();
      PlPlayerController.releaseOwner('pre');
      await player.positions.close();
      await player.errors.close();
      await player.buffers.close();
      await player.completions.close();
    });
  }

  for (final broken in ['音频', '视频', '双轨']) {
    testWidgets('split errors replace only the failed track: $broken', (tester) async {
      await mount(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final player = _Player();
      final both = broken == '双轨';
      final gate = Completer<bool?>();
      var checks = 0;
      final ctr = PlPlayerController.forTesting(player, wifiCheck: () async {
        if (++checks == 1 || !both) return true;
        return gate.future;
      });
      PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'tracks', type: null));
      final main = NetworkSource(videoSource: 'https://track.test/v?sig=hidden',
          audioSource: 'https://track.test/a?sig=hidden');
      final spare = NetworkSource(videoSource: 'https://spare-track.test/v',
          audioSource: 'https://spare-track.test/a');
      final audio = broken != '视频';
      try {
        await ctr.setDataSource(main, autoplay: false, startupFallback: spare, needsWifi: () => both,
            entry: PlayEntry.manual, sourceValid: () => true,
            attempt: PlayAttempt(0, false)..feed = PlayFeed.following);
        await ctr.play();
        player.errors.add('HTTP error 403 Forbidden');
        player.state.failedTrack = audio ? '音频' : '视频';
        player.errors.add('failed to open');
        expect(ctr.startupFailedTrack, audio ? '音频' : '视频');
        await tester.pump(const Duration(milliseconds: 499));
        expect(player.opens, 1);
        await tester.pump(const Duration(milliseconds: 1));
        if (both) {
          expect(checks, 2);
          expect(player.opens, 1);
          player.state.failedTrack = '视频';
          player.errors.add('failed to open');
          expect(ctr.startupFailedTrack, '双轨');
          gate.complete(true);
          await tester.pump();
        }
        expect(player.opens, 2);
        expect(ctr.startupHistory.length, 2);
        final pair = ctr.dataSource;
        expect(pair.videoSource, audio && !both ? main.videoSource : spare.videoSource);
        expect(pair.audioSource, audio ? spare.audioSource : main.audioSource);
        expect(ctr.startupHistory.audioAvailable(main.audioSource!), !audio);
        expect(ctr.startupHistory.videoAvailable(main.videoSource), audio && !both);
        expect(ctr.startupFailedTrack, isNull);
        expect(PixelRuntime.lastOpen?.summary, isNot(contains('hidden')));
      } finally {
        await ctr.pause();
        PlPlayerController.releaseOwner('tracks');
        await player.errors.close();
        await player.buffers.close();
        await player.positions.close();
        await player.completions.close();
      }
    });
  }

  testWidgets('V03 records failed lookup, manual result and survives a later home tap', (tester) async {
    await mount(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final player = _Player();
    final ctr = PlPlayerController.forTesting(player);
    PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'v03', type: null));
    final book = AttemptBook();
    final row = book.add(0)..feed = PlayFeed.following..addressReadyMs = 123;
    final manual = <bool>[];
    try {
      await ctr.setDataSource(NetworkSource(videoSource: 'https://lost.test/v', audioSource: null),
        entry: PlayEntry.manual, attempt: row, autoplay: false, sourceValid: () => true,
        freshTracks: (previous, current) async {
          manual.add(ctr.manualStartupRetry);
          if (manual.length == 1) {
            ctr.noteStartupSelection('无匹配视频', 0, 0);
            return null;
          }
          ctr.noteStartupSelection('已选中', 1, 0);
          return NetworkSource(videoSource: 'https://other.test/v?private', audioSource: null);
        });
      await ctr.play();
      await tester.pump(const Duration(milliseconds: 3500));
      expect(ctr.startupFailed.value, isTrue);
      expect(book.report, contains('最近关注失败　V03 无匹配视频'));
      await ctr.refreshPlayer();
      expect(manual, [false, true]);
      expect(player.opens, 2);
      player.emit(const Duration(milliseconds: 100));
      player.emit(const Duration(milliseconds: 400));
      expect(ctr.startupHistory.length, 0);
      PixelRuntime.startCheck('准备播放器');
      book.add(200)..feed = PlayFeed.home..finish(PlayOutcome.ready, 500);
      expect(book.report, contains('最近入口 首页'));
      expect(book.report, contains('查址 123 ms'));
      expect(book.report, contains('无匹配视频'));
      expect(book.report, contains('手动重试 1 次　已恢复播放'));
      expect(book.report, isNot(contains('.test')));
    } finally {
      await ctr.pause();
      PlPlayerController.releaseOwner('v03');
      await player.errors.close();
      await player.buffers.close();
      await player.positions.close();
      await player.completions.close();
    }
  });

  for (final mode in ['denied', 'late', 'newer', 'pause', 'episode']) {
    testWidgets('audio focus without media reload: $mode', (tester) async {
      await mount(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final player = _Player();
      final ctr = PlPlayerController.forTesting(player);
      PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'focus', type: null));
      final oldSession = audioSessionHandler;
      final fake = _Focus();
      audioSessionHandler = fake;
      try {
        var lookups = 0;
        await ctr.setDataSource(NetworkSource(videoSource: 'https://focus.test/v',
            audioSource: null), autoplay: false, sourceValid: () => true,
          freshTracks: (old, current) async { lookups++; return null; });
        final play = ctr.play();
        await tester.pump();
        if (mode == 'pause' || mode == 'episode') {
          await ctr.pause();
          if (mode == 'episode') ctr.beginEpisodeChange();
          final releases = fake.releases;
          fake.pending.complete(true);
          await play;
          await tester.pump(const Duration(seconds: 5));
          expect(fake.releases, releases + 1);
          expect(ctr.startupFailed.value, isFalse);
          expect(player.state.playing, isFalse);
          expect(player.opens, 1);
          expect(lookups, 0);
          return;
        }
        if (mode == 'denied') {
          fake.pending.complete(false);
        } else {
          await tester.pump(const Duration(seconds: 4));
        }
        await tester.pump();
        await play;
        expect(ctr.focusFailed, isTrue);
        expect(ctr.startupFailed.value, isTrue);
        expect(player.state.playing, isFalse);
        if (mode == 'late') {
          fake.pending.complete(true);
          await tester.pump();
          expect(fake.releases, 1);
          expect(player.state.playing, isFalse);
        }
        await Future.wait([ctr.refreshPlayer(), ctr.refreshPlayer()]);
        expect(fake.requests, 2);
        expect(ctr.startupFailed.value, isFalse);
        expect(ctr.focusFailed, isFalse);
        expect(player.state.playing, isTrue);
        if (mode == 'newer') {
          fake.pending.complete(true);
          await tester.pump();
          expect(fake.releases, 0);
        }
        expect(player.opens, 1);
        expect(lookups, 0);
        await ctr.pause();
      } finally {
        audioSessionHandler = oldSession;
        PlPlayerController.releaseOwner('focus');
        unawaited(SmartDialog.dismiss(status: SmartStatus.allToast));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 4));
        await player.positions.close();
        await player.errors.close();
        await player.buffers.close();
        await player.completions.close();
      }
    });
  }

  testWidgets('preinitialized user playback records a start without a fake first frame', (tester) async {
    await mount(tester);
    final player = _Player();
    final ctr = PlPlayerController.forTesting(player);
    PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'ready', type: null));
    await open(ctr, PlaybackResume());
    final row = PlayAttempt(0, false)..initialized = true;
    final count = PixelRuntime.history.length;
    await ctr.playInitialized(row);
    expect(row.result, PlayOutcome.ready);
    expect(PixelRuntime.history.length, count);
    PlPlayerController.releaseOwner('ready');
    await tester.pump(const Duration(seconds: 1));
    await player.positions.close();
    await player.completions.close();
  });

  test('latest selection survives a late CID even if the newer lookup failed', () async {
    final page = videoPage(VideoType.ugc);
    final lateCid = Completer<int>();
    final earlier = page.chooseEpisode(true);
    final result = lateCid.future.then((_) => page.acceptEpisode(earlier));
    final latest = page.chooseEpisode(true);
    lateCid.complete(10);
    expect(await result, isFalse);
    expect(page.acceptEpisode(latest), isTrue);
    final leaving = page.chooseEpisode(false);
    page.leavePlayback();
    expect(page.acceptEpisode(leaving), isFalse);
    PlPlayerController.releaseOwner(page.heroTag);
  });

  testWidgets('permission denied without an expansion never opens media', (tester) async {
    await mount(tester);
    final player = _Player();
    final controller = PlPlayerController.forTesting(player);
    PlPlayerController.setPlayCallBack(null, playOwner: (tag: 'protect', type: null));
    var denied = 0;
    await controller.setDataSource(
      NetworkSource(videoSource: 'test://unexpanded', audioSource: null),
      sourceValid: () => true,
      needsWifi: () => true,
      onBlocked: () => denied++,
      autoplay: false, bvid: 'BV1test', cid: 1,
    );
    expect(denied, 1);
    expect(player.opened.isCompleted, isFalse);
    expect(controller.dataStatus.value, DataStatus.none);
    await open(controller, PlaybackResume());
    expect(player.opened.isCompleted, isTrue);
    final ticket = controller.resumeTicket;
    controller.beginEpisodeChange();
    expect(controller.canResume(ticket), isFalse);
    PlPlayerController.releaseOwner('protect');
    await tester.pump(const Duration(seconds: 1));
    await player.positions.close();
    await player.completions.close();
  });

  testWidgets('source switch ignores old events and accepts the new position', (tester) async {
    await mount(tester);
    final player = _Player();
    final controller = PlPlayerController.forTesting(player);
    await open(controller, PlaybackResume());
    final seen = <Duration>[];
    var ended = 0;
    controller
      ..addPositionListener(seen.add)
      ..addStatusLister((status) {
        if (status.isCompleted) ended++;
      });
    controller.beginEpisodeChange();
    expect(controller.dataStatus.value, DataStatus.none);
    player.state.completed = true;
    player.emit(history);
    player.completions.add(true);
    expect(seen, isEmpty);
    expect(ended, 0);
    player.openGate = Completer<void>();
    final switching = controller.setDataSource(
      NetworkSource(videoSource: 'test://second', audioSource: null),
      autoplay: false,
      bvid: 'BV2test',
      cid: 2,
    );
    player.emit(history);
    player.completions.add(true);
    await tester.pump();
    expect(player.current.single.uri, contains('second'));
    player.emit(history);
    player.completions.add(true);
    player.state.completed = false;
    player.openGate!.complete();
    await switching;
    expect(controller.dataStatus.value, DataStatus.loaded);
    player.emit(const Duration(seconds: 1));
    // A stale notification after open disagrees with the live player state.
    player.positions.add(history);
    player.completions.add(true);
    expect(seen, [const Duration(seconds: 1)]);
    expect(ended, 0);
    player.state.completed = true;
    player.completions.add(true);
    expect(ended, 1);
    await tester.pump(const Duration(seconds: 1));
    await player.positions.close();
    await player.completions.close();
  });

  testWidgets(
    'last user choice waits for native loading and wins over Media.start',
    (tester) async {
      await mount(tester);
      final player = _Player();
      final controller = PlPlayerController.forTesting(player);
      final resume = PlaybackResume(history);
      await open(controller, resume);
      expect(controller.dataStatus.value, DataStatus.loaded);
      expect(player.current.single.start, history);
      await controller.seekTo(const Duration(seconds: 20));
      await controller.seekTo(Duration.zero);
      expect(player.seeks, isEmpty);
      expect(resume.pendingTarget, Duration.zero);
      controller.enableHeart = true;
      expect(
        controller.makeHeartBeat(
          6,
          type: HeartBeatType.completed,
          isManual: true,
          playbackResume: resume,
          bvid: 'BV1test',
          cid: 1,
        ),
        isNull,
      );
      player.emit(history);
      expect(player.seeks, [Duration.zero]);
      expect(resume.pendingTarget, Duration.zero);
      player
        ..emit(Duration.zero)
        ..emit(const Duration(seconds: 2));
      expect(resume.pendingTarget, isNull);
      await tester.runAsync(() async {
        await controller.makeHeartBeat(
          2,
          type: HeartBeatType.completed,
          isManual: true,
          playbackResume: resume,
          bvid: 'BV1test',
          cid: 1,
        );
      });
      expect(reportedProgress, [2]);
      expect(find.text('已跳转至上次观看位置'), findsNothing);
      await player.positions.close();
    },
  );

  testWidgets(
    'initialization keeps the manual target and reapplies it after open',
    (tester) async {
      await mount(tester);
      final player = _Player()..openGate = Completer<void>();
      final controller = PlPlayerController.forTesting(player);
      final resume = PlaybackResume(history);
      final opening = open(controller, resume);
      await player.opened.future;
      await controller.seekTo(Duration.zero);
      player.emit(history);
      expect(player.seeks, isEmpty);
      player.openGate!.complete();
      await opening;
      expect(player.seeks, [Duration.zero]);
      player.emit(Duration.zero);
      expect(resume.pendingTarget, isNull);
      await player.positions.close();
    },
  );

  testWidgets(
    'restarting after recovery at 53 seconds can report two seconds on exit',
    (tester) async {
      await mount(tester);
      const target = Duration(seconds: 53);
      final player = _Player();
      final controller = PlPlayerController.forTesting(player);
      final resume = PlaybackResume(target);
      await open(controller, resume);
      player.emit(target);
      expect(resume.pendingTarget, isNull);
      await controller.seekTo(Duration.zero);
      expect(player.seeks, [Duration.zero]);
      player
        ..emit(Duration.zero)
        ..emit(const Duration(seconds: 2));
      controller.enableHeart = true;
      await tester.runAsync(() async {
        await controller.makeHeartBeat(
          2,
          type: HeartBeatType.completed,
          isManual: true,
          playbackResume: resume,
          bvid: 'BV1test',
          cid: 1,
        );
      });
      expect(reportedProgress, [2]);
      await player.positions.close();
      unawaited(SmartDialog.dismiss(status: SmartStatus.allToast));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'position reached during initialization is confirmed before automatic skip',
    (tester) async {
      await mount(tester);
      final player = _Player()..openGate = Completer<void>();
      final controller = PlPlayerController.forTesting(player);
      final resume = PlaybackResume(history);
      final block = _BlockController(controller, resume, player);
      block.segmentList.add(
        SegmentModel(
          uuid: 'test',
          segmentType: SegmentType.sponsor,
          segment: (3347000, 3360000),
          skipType: SkipType.alwaysSkip,
        ),
      );
      block.initSkip();
      final opening = open(controller, resume);
      await player.opened.future;
      player.emit(history);
      expect(resume.pendingTarget, history);
      expect(player.seeks, isEmpty);
      player.openGate!.complete();
      await opening;
      expect(resume.pendingTarget, isNull);
      player.emit(history);
      expect(player.seeks, [const Duration(seconds: 3360)]);
      block.cancelBlockListener();
      await player.positions.close();
      unawaited(SmartDialog.dismiss(status: SmartStatus.allToast));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'SponsorBlock detail button replaces the pending history with user target',
    (tester) async {
      await mount(tester);
      final player = _Player();
      final controller = PlPlayerController.forTesting(player);
      final resume = PlaybackResume(history);
      final block = _BlockController(controller, resume, player);
      await open(controller, resume);
      block.segmentList.add(
        SegmentModel(
          uuid: 'test',
          segmentType: SegmentType.sponsor,
          segment: (10000, 20000),
          skipType: SkipType.skipManually,
        ),
      );
      block.showSBDetail();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('跳过此片段'));
      await tester.pumpAndSettle();
      expect(resume.pendingTarget, const Duration(seconds: 20));
      expect(resume.hasUserTarget, isTrue);
      player.emit(history);
      expect(player.seeks, [const Duration(seconds: 20)]);
      player.emit(const Duration(seconds: 20));
      expect(resume.pendingTarget, isNull);
      await player.positions.close();
    },
  );
}
