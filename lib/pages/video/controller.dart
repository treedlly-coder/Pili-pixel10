import 'package:PiliPlus/plugin/pl_player/pixel_engine.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/utils/pixel_policy.dart';
import 'package:PiliPlus/utils/pixel_playback.dart';
import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'dart:async';
import 'package:dio/dio.dart' show CancelToken;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'dart:convert' show jsonDecode, utf8;
import 'dart:io';
import 'dart:math' show Random, min;
import 'dart:ui';

import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/common/widgets/scaffold/mini_scaffold.dart';
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/list_order.dart';
import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/source_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/media_list/media_list.dart';
import 'package:PiliPlus/models_new/video/video_play_info/data.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/models_new/video/video_stein_edgeinfo/data.dart';
import 'package:PiliPlus/pages/search/widgets/search_text.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/medialist/view.dart';
import 'package:PiliPlus/pages/video/note/view.dart';
import 'package:PiliPlus/pages/video/post_panel/view.dart';
import 'package:PiliPlus/pages/video/widgets/header_control.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/heart_beat_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/playback_resume.dart';
import 'package:PiliPlus/services/shutdown_timer_service.dart' show shutdownTimerService;
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/connectivity_utils.dart';
import 'package:PiliPlus/utils/extension/iterable_ext.dart';
import 'package:PiliPlus/utils/extension/nested_scroll_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/reply_scheme_helper.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/subtitle_utils.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:collection/collection.dart';
import 'package:extended_nested_scroll_view/extended_nested_scroll_view.dart'
    show ExtendedNestedScrollViewState;
import 'package:flutter/foundation.dart' show kDebugMode, compute;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:PiliPlus/utils/pixel_volume.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:PiliPlus/plugin/pl_player/media3_player.dart' show Player;

typedef SubtitleData = ({bool isData, String id});

class VideoDetailController extends GetxController
    with GetTickerProviderStateMixin, BlockMixin {
  /// 路由传参
  late final Map args;
  late String bvid;
  late int aid;
  late final RxInt cid;
  int? epId;
  int? seasonId;
  int? pgcType;
  late final String heroTag;
  late final RxString cover;

  // 视频类型 默认投稿视频
  late final VideoType videoType;
  @override
  late final isUgc = videoType == VideoType.ugc;
  VideoType? _actualVideoType;
  late final ugcIntroCtr = Get.find<UgcIntroController>(tag: heroTag);
  late final pgcIntroCtr = Get.find<PgcIntroController>(tag: heroTag);

  // 页面来源 稍后再看 收藏夹
  late bool isPlayAll;
  late SourceType sourceType;
  late ListOrder _listOrder = ListOrder.asc;
  ListOrder get listOrder => _listOrder;
  static final _random = Random();
  List<int> _shuffledPages = [];
  int _shufflePageIdx = 0;
  late final RxList<MediaListItemModel> mediaList = <MediaListItemModel>[].obs;
  late String watchLaterTitle;

  Object? pageOwner;

  /// 横屏模式下竖屏才可 pop（横屏由播放器自己接管返回）
  bool canPopPage({required bool isPortrait}) =>
      !plPlayerController.isFullScreen.value &&
      (horizontalScreen || isPortrait);

  /// tabs相关配置
  late TabController tabCtr;

  // 请求返回的视频信息
  late PlayUrlModel data;
  final RxBool videoState = false.obs;

  /// 播放器配置 画质 音质 解码格式
  final Rxn<VideoQuality> currentVideoQa = Rxn<VideoQuality>();
  AudioQuality? currentAudioQa;
  late VideoDecodeFormatType currentDecodeFormats;

  // 是否开始自动播放 存在多p的情况下，第二p需要为true
  final RxBool _autoPlay = Pref.autoPlayEnable.obs;
  final _episodePlayback = EpisodePlayback();
  bool _autoPlayNetworkChecked = false;
  bool _networkBlocked = false;
  bool _explicitPlay = false;
  int? _tap;
  void _cancelForAction() {
    if (_switchAt == null) cancelPrediction();
  }

  final _choices = SelectionEpoch();
  PlayAttempt? _attempt;
  int? _switchAt;
  int? _manualChoice;
  void Function()? _deferredEnd;

  bool deferNaturalEnd(void Function() resume) {
    if (_manualChoice == null) return false;
    _deferredEnd ??= resume;
    return true;
  }

  void releaseChoice(int choice) {
    if (_manualChoice != choice) return;
    _manualChoice = null;
    final resume = _deferredEnd;
    _deferredEnd = null;
    if (_choices.accepts(choice) && _ownsPlayback) resume?.call();
  }

  int chooseEpisode(bool manual) {
    if (manual) cancelPrediction();
    _selectedAt = PixelRuntime.elapsed;
    final ticket = _choices.reserve();
    if (manual) _manualChoice = ticket;
    return ticket;
  }
  int? _selectedAt;
  bool acceptEpisode(int choice) {
    if (!_ownsPlayback || !_choices.accepts(choice)) return false;
    _manualChoice = null;
    _deferredEnd = null;
    _switchAt = _selectedAt;
    return true;
  }

  void leavePlayback() {
    _detachCaptions();
    cancelPendingTap();
    _choices.reserve();
    _manualChoice = null;
    _deferredEnd = null;
    _attempt?.finish(PlayOutcome.abandoned);
    _switchAt = null;
    cancelPrediction();
  }

  final _next = NextSlot<PlayUrlModel>();
  StreamSubscription<List<ConnectivityResult>>? _networkWatch;
  Timer? _expiry;
  CancelToken? _cancel;
  int? _link;
  int _lastSecond = -1, _predictionRevision = -1;
  PredictionBudget _budget = PredictionBudget();
  bool _sent = false;

  void cancelPrediction({bool hit = false}) {
    if (_sent && !hit) PixelRuntime.discarded++;
    _sent = false;
    _next.clear();
    _expiry?.cancel();
    _networkWatch?.cancel();
    _networkWatch = null;
    _cancel?.cancel();
    _cancel = null;
    _link = null;
  }

  Object _predictionKey(String bv, int part, int? episode) => (
    bv, part, episode, seasonId, Accounts.get(AccountType.video),
    Accounts.get(AccountType.video).mid, Accounts.feedGeneration,
    _actualVideoType ?? videoType, currLang.value, plPlayerController.tryLook,
    VideoQuality.high108060.code,
    plPlayerController.playRepeat, plPlayerController.playbackSpeed,
  );

  bool get _continuing => !listOrder.isShuffle && !shutdownTimerService.isWaiting &&
      (plPlayerController.playRepeat == PlayRepeat.listOrder ||
       plPlayerController.playRepeat == PlayRepeat.listCycle ||
       plPlayerController.playRepeat == PlayRepeat.autoPlayRelated);

  void considerNext(int seconds) {
    if (!PixelRuntime.enabled || !_ownsPlayback) return;
    final player = plPlayerController;
    if (_predictionRevision != player.predictionRevision) {
      _predictionRevision = player.predictionRevision;
      cancelPrediction();
    }
    if (seconds == _lastSecond) return;
    _lastSecond = seconds;
    if (_next.busy || !player.playerStatus.isPlaying || player.isLive ||
        player.isBuffering.value ||
        currLang.value != null || !_continuing ||
        !NextSlot.tail(seconds, player.duration.value, player.playbackSpeed)) return;
    try {
      if (isUgc && ugcIntroCtr.videoDetail.value.listOrder.isShuffle) return;
      final pages = isUgc ? ugcIntroCtr.videoDetail.value.pages : pgcIntroCtr.episodes;
      if (pages == null || pages.length < 2 ||
          (isUgc && ugcIntroCtr.videoDetail.value.rights?.isSteinGate == 1)) return;
      final index = pages.indexWhere((item) => item.cid == cid.value);
      if (index < 0 || index + 1 >= pages.length) return;
      final next = pages[index + 1];
      final part = next.cid;
      final episode = isUgc ? epId : next.epId ?? next.id;
      if (part == null || part == cid.value || (!isUgc && episode == null)) return;
      if (!_budget.claim(PixelRuntime.elapsed)) return;
      unawaited(_prepareNext(next.bvid ?? bvid, part, episode));
    } catch (_) {
      // The introduction may have been disposed during a route change.
    }
  }

  bool _usable(PlayUrlModel model) {
    final dash = model.dash;
    if (dash == null || dash.video?.isNotEmpty != true ||
        model.supportFormats?.isNotEmpty != true ||
        model.acceptDesc?.contains('试看') == true) return false;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    for (final item in [...?dash.video, ...?dash.audio]) {
      if (item.playUrls.isEmpty ||
          !item.playUrls.every((url) => validMediaAddress(url, now))) return false;
    }
    return true;
  }

  Future<void> _prepareNext(String bv, int part, int? episode) async {
    final key = _predictionKey(bv, part, episode);
    final ticket = _next.begin(key, PixelRuntime.elapsed);
    final revision = _sourceRevision;
    bool active() => _next.active(ticket, PixelRuntime.elapsed);
    bool valid() => active() && revision == _sourceRevision && _ownsPlayback &&
        plPlayerController.playerStatus.isPlaying && _continuing &&
        _predictionRevision == plPlayerController.predictionRevision &&
        key == _predictionKey(bv, part, episode);
    var saved = false;
    try {
      final link = await PixelRuntime.predictionLink();
      if (link == null || !valid() || plPlayerController.isBuffering.value) return;
      _link = link;
      _expiry = Timer(const Duration(seconds: 35), () {
        if (_next.busy) cancelPrediction();
      });
      _networkWatch = Connectivity().onConnectivityChanged.listen((links) async {
        if (!active()) return;
        final current = await PixelRuntime.predictionLink();
        if (active() && (link != current || !links.contains(ConnectivityResult.wifi))) {
          cancelPrediction();
        }
      }, onError: (Object _) {
        if (active()) cancelPrediction();
      });
      _cancel = CancelToken();
      _sent = true;
      PixelRuntime.planned++;
      final response = await VideoHttp.videoUrl(
        bvid: bv, cid: part, epid: episode, seasonId: seasonId,
        videoType: _actualVideoType ?? videoType, qn: VideoQuality.high108060.code,
        tryLook: plPlayerController.tryLook, cancelToken: _cancel,
      );
      final model = response.dataOrNull;
      if (model == null || !valid() || !_usable(model)) return;
      if (await PixelRuntime.predictionLink() != link || !valid()) return;
      saved = _next.put(ticket, PixelRuntime.elapsed, model);
    } catch (_) {
      // Foreground playback always has its ordinary uncached request.
    } finally {
      if (!saved && active()) cancelPrediction();
    }
  }

  void Function()? bindPlayer;
  bool get networkBlocked => _networkBlocked;

  int? _pageMs;
  void _attachFeed(PlayAttempt? row) {
    final feed = args['playFeed'];
    if (row == null || feed is! PlayFeed || _sourceRevision != 0 || row.switching ||
        args['bvid'] != bvid || args['cid'] != cid.value || isPlayAll) return;
    row..feed = feed
      ..cardToPageMs = _pageMs
      ..cidMs = args['cidMs'] as int?
      ..embeddedCid = args['embeddedCid'] as bool?;
  }

  Future<void> playInitialized(int pressedAt) async {
    final player = plPlayerController;
    if (!_ownsPlayback || !player.isCurrentVideoSource(bvid: bvid, cid: cid.value)) return;
    if (!PixelRuntime.enabled) return player.play();
    _attempt?.finish(PlayOutcome.replaced);
    final row = _attempt = PixelRuntime.beginAttempt(at: pressedAt);
    _attachFeed(row);
    row.initialized = true;
    row.addressReadyMs = _manualAddress.take(_sourceRevision, cid.value);
    await player.playInitialized(row,
        earlyRenewal: _canProbeTracks);
  }

  // A tap on a visible cover while the first URL is loading belongs to
  // that request only. Do not start a second lookup or turn on autoplay yet.
  int? _pendingTap;
  bool _awaitingTracks = false;
  void cancelPendingTap() => _pendingTap = null;

  bool queueCoverTap(int at) {
    if (!isQuerying || !_awaitingTracks || !_ownsPlayback || _autoPlay.value ||
        _pendingTap != null) return false;
    _pendingTap = at;
    PixelRuntime.playbackStep = '已点击，等待播放地址';
    return true;
  }

  void requestManualPlay([int? at]) {
    _tap = at;
    _explicitPlay = true;
    _episodePlayback.tappedPlay();
    _networkBlocked = false;
    _autoPlay.value = true;
  }

  void _showPlaybackCover() {
    _autoPlay.value = false;
    videoState.value = false;
    if (!_ownsPlayback) return;
    plPlayerController.exitToCover();
  }

  final videoPlayerKey = GlobalKey();
  final childKey = GlobalKey<MiniScaffoldState>();

  PlPlayerController plPlayerController = PlPlayerController.getInstance();
  bool get removeSafeArea => plPlayerController.removeSafeArea;
  double get uiScale => plPlayerController.uiScale;

  late VideoItem firstVideo;
  String? videoUrl;
  String? audioUrl;
  List<({String url, int ms})> _segments = const [];
  Duration? defaultST;
  PlaybackResume _playbackResume = PlaybackResume();
  final _playInfo = RetryableRequest<LoadingState<PlayInfoData>>();
  int? _playInfoMid;
  bool _initialProgressSelected = false;
  int _sourceRevision = 0;
  final _manualAddress = PendingAddress();
  Duration? playedTime;

  String playedTimePos(bool hasParams) {
    final pos = playedTime?.inMilliseconds;
    if (pos != null && pos > 0) {
      return '${hasParams ? '&' : '?'}t=${pos / 1000}';
    }
    return '';
  }

  int _rotate = 0;
  int calcRotate(int value) => (_rotate + value) % 360;
  set rotate(int value) {
    if (_rotate == value) return;
    final player = plPlayerController.videoPlayerController;
    if (player == null) return;
    _rotate = value;
    player.setPicture('rotation', value);
  }

  late final headerCtrKey = GlobalKey<TimeBatteryMixin>();

  Box setting = GStorage.setting;

  // 预设的解码格式
  late List<VideoDecodeFormatType> preferCodecs = Pref.preferCodecs;

  bool get showReply => isUgc
      ? plPlayerController.showVideoReply
      : plPlayerController.showBangumiReply;

  bool get showRelatedVideo => plPlayerController.showRelatedVideo;

  ScrollController? introScrollCtr;
  ScrollController get effectiveIntroScrollCtr =>
      introScrollCtr ??= ScrollController();

  PlayerStatus? playerStatus;

  late final scrollKey = GlobalKey<ExtendedNestedScrollViewState>();
  late final RxBool isVertical;
  late final RxDouble scrollRatio = 0.0.obs;

  ScrollController? _scrollCtr;
  ScrollController get scrollCtr => _scrollCtr ??= ScrollController();

  late bool isExpanding = false;
  late bool isCollapsing = false;

  late double minVideoHeight;
  late double maxVideoHeight;
  late double videoHeight;
  late double animHeight;

  AnimationController? animController;
  AnimationController get animationController =>
      animController ??= (AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 200),
      )..addListener(_animListener));

  void refreshPage() {
    scrollKey.currentState?.refresh();
  }

  void _animListener() {
    if (animationController.isForwardOrCompleted) {
      _calcAnimHeight();
      refreshPage();
    }
  }

  void _calcAnimHeight() {
    if (isExpanding) {
      animHeight = clampDouble(
        videoHeight * animationController.value,
        kToolbarHeight,
        videoHeight,
      );
    } else if (isCollapsing) {
      animHeight = clampDouble(
        maxVideoHeight -
            (maxVideoHeight - minVideoHeight) * animationController.value,
        minVideoHeight,
        maxVideoHeight,
      );
    }
  }

  void animToTop() {
    scrollKey.currentState?.animToTop();
  }

  bool _needAnimOnDimensionChanged(bool isVertical) {
    if (isFullScreen) {
      if (PlatformUtils.isMobile) {
        plPlayerController.changeOrientation(isVertical: isVertical);
      }
      return false;
    }
    return true;
  }

  @pragma('vm:notify-debugger-on-exception')
  void _setVideoHeight() {
    try {
      var width = firstVideo.width;
      var height = firstVideo.height;
      if (width == null || height == null) {
        if (isUgc) {
          final cid = this.cid.value;
          final part = ugcIntroCtr.videoDetail.value.pages?.firstWhereOrNull(
            (e) => e.cid == cid,
          );
          if (part != null) {
            final dimension = part.dimension!;
            width = dimension.width!;
            height = dimension.height!;
          } else {
            return;
          }
        } else {
          return;
        }
      }
      final isVertical = height > width;
      if (_scrollCtr?.hasClients != true) {
        videoHeight = isVertical ? maxVideoHeight : minVideoHeight;
        if (this.isVertical.value != isVertical) {
          this.isVertical.value = isVertical;
          _needAnimOnDimensionChanged(isVertical);
        }
        return;
      }
      if (this.isVertical.value != isVertical) {
        this.isVertical.value = isVertical;
        double videoHeight = isVertical ? maxVideoHeight : minVideoHeight;
        if (this.videoHeight != videoHeight) {
          if (videoHeight > this.videoHeight) {
            // current minVideoHeight
            if (_needAnimOnDimensionChanged(isVertical)) {
              isExpanding = true;
              animationController.forward(
                from: (minVideoHeight - scrollCtr.offset) / maxVideoHeight,
              );
            }
            this.videoHeight = maxVideoHeight;
          } else {
            // current maxVideoHeight
            final currentHeight = (maxVideoHeight - scrollCtr.offset)
                .toPrecision(2);
            double minVideoHeightPrecise = minVideoHeight.toPrecision(2);
            if (currentHeight == minVideoHeightPrecise) {
              this.videoHeight = minVideoHeight;
              if (_needAnimOnDimensionChanged(isVertical)) {
                isExpanding = true;
                animationController.forward(from: 1);
              }
            } else if (currentHeight < minVideoHeightPrecise) {
              // expand
              if (_needAnimOnDimensionChanged(isVertical)) {
                isExpanding = true;
                animationController.forward(
                  from: currentHeight / minVideoHeight,
                );
              }
              this.videoHeight = minVideoHeight;
            } else {
              // collapse
              if (_needAnimOnDimensionChanged(isVertical)) {
                isCollapsing = true;
                animationController.forward(
                  from: scrollCtr.offset / (maxVideoHeight - minVideoHeight),
                );
              }
              this.videoHeight = minVideoHeight;
            }
          }
        }
      } else {
        if (scrollCtr.offset != 0) {
          isExpanding = true;
          animationController.forward(from: 1 - scrollCtr.offset / videoHeight);
        }
      }
    } catch (_) {}
  }

  final isLoginVideo = Accounts.get(AccountType.video).isLogin;

  /// 注册全屏画质切换回调。
  /// 必须在 onInit 和 didPopNext 中调用，因为 PlPlayerController 是单例，
  /// 新视频页面的 onInit 会覆盖回调为新 controller 的闭包，返回后需重新注册。
  void setupFullScreenQualitySwitch() {
    plPlayerController.onFullScreenChanged = _handleFullScreen;
  }

  Future<void> _handleFullScreen(bool fs) async {
      if (isClosed || PlPlayerController.playOwner?.tag != heroTag) return;
      if (!fs || plPlayerController.isLive || !_autoPlay.value) return;
      if (isQuerying) return;
      PlayUrlModel data;
      try {
        data = this.data;
      } catch (_) {
        return;
      }
      if (data.dash == null) return;
      final halfScreenQa = Pref.defaultVideoQaHalfScreen;
      if (halfScreenQa == null) return;
      final revision = _sourceRevision;
      final isWiFi = await ConnectivityUtils.wifiStatus;
      if (isWiFi == null || !_autoPlay.value || revision != _sourceRevision) return;
      if (isClosed || PlPlayerController.playOwner?.tag != heroTag ||
          !identical(data, this.data) || !plPlayerController.isFullScreen.value) return;
      if (!isWiFi && PlatformUtils.isMobile && Pref.autoPlayWifiOnly && !_explicitPlay) return;
      final fsQa = isWiFi ? Pref.defaultVideoQa : Pref.defaultVideoQaCellular;
      final curHighestVideoQa = data.dash!.video!.first.quality.code;
      int targetQa = curHighestVideoQa;
      if (data.acceptQuality?.isNotEmpty == true && fsQa <= curHighestVideoQa) {
        targetQa = data.acceptQuality!.findClosestTarget(
          (e) => e <= fsQa,
          (a, b) => a > b ? a : b,
        );
      }
      // 只升不降：目标 ≤ 当前则跳过切换，保留（可能是手动选择的）当前画质，
      // 避免进全屏降档重载闪屏。半屏/全屏预设回落到同一可用画质时也走此分支。
      final curQa = currentVideoQa.value?.code;
      if (curQa != null && targetQa <= curQa) {
        plPlayerController.cacheVideoQa = curQa;
        return;
      }
      plPlayerController.cacheVideoQa = targetQa;
      currentVideoQa.value = VideoQuality.fromCode(targetQa);
      updatePlayer(fullscreen: true);
  }

  /// 播放器内手动切换画质的持久化路由：在哪个场景改就写哪个场景的设置
  /// （docs/adr/0002）。桌面端无半屏/蜂窝概念，固定写全屏默认画质；
  /// 半屏为「跟随」时与全屏同值，写当前网络的全屏画质。
  Future<void> persistVideoQa(int quality) async {
    if (plPlayerController.tempPlayerConf) {
      return;
    }
    final String key;
    if (!PlatformUtils.isMobile) {
      key = SettingBoxKey.defaultVideoQa;
    } else if (!plPlayerController.isFullScreen.value &&
        Pref.defaultVideoQaHalfScreen != null) {
      key = SettingBoxKey.defaultVideoQaHalfScreen;
    } else {
      final wifi = await ConnectivityUtils.wifiStatus;
      if (wifi == null || isClosed || !_ownsPlayback) return;
      key = wifi
          ? SettingBoxKey.defaultVideoQa
          : SettingBoxKey.defaultVideoQaCellular;
    }
    GStorage.setting.put(key, quality);
  }

  @override
  void onInit() {
    super.onInit();
    args = Get.arguments;
    if (args['cardAt'] case final int at) _pageMs = PixelRuntime.elapsed - at;

    videoType = args['videoType'];
    if (videoType == VideoType.pgc) {
      if (!isLoginVideo) {
        _actualVideoType = VideoType.ugc;
      }
    }

    bvid = args['bvid'];
    aid = args['aid'];
    cid = RxInt(args['cid']);
    epId = args['epId'];
    seasonId = args['seasonId'];
    pgcType = args['pgcType'];
    heroTag = args['heroTag'];
    cover = RxString(args['cover'] ?? '');
    isVertical = RxBool(args['isVertical'] ?? false);

    sourceType = args['sourceType'] ?? SourceType.normal;
    isPlayAll = sourceType != SourceType.normal;
    if (isPlayAll) {
      watchLaterTitle = args['favTitle'];
      _listOrder = args['desc'] == true ? ListOrder.desc : ListOrder.asc;
      getMediaList();
    }

    tabCtr = TabController(
      length: 2,
      vsync: this,
      initialIndex: Pref.defaultShowComment || args.containsKey(rootRpIdKey)
          ? 1
          : 0,
    );

    // 进入全屏时切换到全屏默认画质
    if (PlatformUtils.isMobile) {
      setupFullScreenQualitySwitch();
    }
  }

  Future<void> getMediaList({
    bool isReverse = false,
    bool isLoadPrevious = false,
    int? pn,
  }) async {
    final count = args['count'];
    if (!isReverse && !isLoadPrevious) {
      if (_listOrder.isShuffle && pn == null) {
        // shuffle mode load-more: use next page from shuffled sequence
        pn = _nextShufflePage();
        if (pn == null) return;
      } else if (count != null && mediaList.length >= count) {
        return;
      }
    }
    final isShufflePn = pn != null;
    final res = await UserHttp.getMediaList(
      type: args['mediaType'] ?? sourceType.mediaType,
      bizId: args['mediaId'] ?? -1,
      ps: 20,
      direction: isLoadPrevious ? true : false,
      pn: pn,
      oid: isShufflePn
          ? null
          : isReverse
          ? null
          : mediaList.isEmpty
          ? args['isContinuePlaying'] == true
                ? args['oid']
                : null
          : isLoadPrevious
          ? mediaList.first.aid
          : mediaList.last.aid,
      otype: isShufflePn
          ? null
          : isReverse
          ? null
          : mediaList.isEmpty
          ? null
          : isLoadPrevious
          ? mediaList.first.type
          : mediaList.last.type,
      desc: _listOrder.isDesc,
      sortField: args['sortField'] ?? 1,
      withCurrent: mediaList.isEmpty && args['isContinuePlaying'] == true
          ? true
          : false,
    );
    if (res case Success(:final response)) {
      if (response.mediaList.isNotEmpty) {
        if (isReverse) {
          mediaList.value = response.mediaList;
          if (_listOrder.isShuffle) {
            mediaList.shuffle();
          }
          for (final item in mediaList) {
            if (item.cid != null) {
              try {
                ugcIntroCtr.onChangeEpisode(item);
              } catch (_) {}
              break;
            }
          }
        } else if (isLoadPrevious) {
          mediaList.insertAll(0, response.mediaList);
        } else if (_listOrder.isShuffle) {
          _shuffleInsert(response.mediaList);
        } else {
          mediaList.addAll(response.mediaList);
        }
      }
    } else {
      res.toast();
    }
  }

  void _shuffleInsert(List<MediaListItemModel> newItems) {
    if (newItems.isEmpty) return;
    final currentIdx = mediaList.indexWhere((e) => e.bvid == bvid);
    final insertStart = currentIdx < 0 ? 0 : currentIdx + 1;
    // Positions: insertStart..mediaList.length (inclusive, "append" is valid)
    final available = mediaList.length - insertStart + 1;
    final pickCount = newItems.length.clamp(0, available);
    final range = List.generate(available, (i) => insertStart + i);
    // Fisher-Yates partial shuffle for unique positions
    for (int i = 0; i < pickCount; i++) {
      final j = i + _random.nextInt(range.length - i);
      final temp = range[i];
      range[i] = range[j];
      range[j] = temp;
    }
    final positions = range.sublist(0, pickCount)..sort();
    // Insert back-to-front to preserve earlier indices
    for (int i = pickCount - 1; i >= 0; i--) {
      mediaList.insert(positions[i], newItems[i]);
    }
  }

  void _initShufflePages() {
    final count = args['count'];
    if (count == null || count <= 0) {
      _shuffledPages = [1];
      _shufflePageIdx = 0;
      return;
    }
    final totalPages = (count / 20).ceil();
    _shuffledPages = List.generate(totalPages, (i) => i + 1);
    _shuffledPages.shuffle(_random);
    // Ensure first page has enough items to trigger load-more
    final firstPageLastItem = count - (totalPages - 1) * 20;
    if (_shuffledPages[0] == totalPages && firstPageLastItem < 2) {
      for (int i = 1; i < _shuffledPages.length; i++) {
        if (_shuffledPages[i] != totalPages) {
          final temp = _shuffledPages[0];
          _shuffledPages[0] = _shuffledPages[i];
          _shuffledPages[i] = temp;
          break;
        }
      }
    }
    _shufflePageIdx = 0;
  }

  int? _nextShufflePage() {
    if (_shufflePageIdx >= _shuffledPages.length) return null;
    return _shuffledPages[_shufflePageIdx++];
  }

  // 稍后再看面板展开
  void showMediaListPanel(BuildContext context) {
    if (mediaList.isNotEmpty) {
      Widget panel() => MediaListPanel(
        mediaList: mediaList,
        onChangeEpisode: (episode, {bool manual = false}) async {
          try {
            return await ugcIntroCtr.onChangeEpisode(episode, manual: manual);
          } catch (_) {}
          return false;
        },
        panelTitle: watchLaterTitle,
        bvid: bvid,
        count: args['count'],
        loadMoreMedia: getMediaList,
        listOrder: _listOrder,
        onReverse: () {
          _listOrder = _listOrder.next;
          if (_listOrder.isShuffle) {
            _initShufflePages();
            final pn = _nextShufflePage();
            getMediaList(isReverse: true, pn: pn);
          } else {
            _shuffledPages = [];
            _shufflePageIdx = 0;
            getMediaList(isReverse: true);
          }
        },
        loadPrevious: args['isContinuePlaying'] == true
            ? () => getMediaList(isLoadPrevious: true)
            : null,
        onDelete:
            sourceType == SourceType.watchLater ||
                (sourceType == SourceType.fav && args['isOwner'] == true)
            ? (item, index) async {
                if (sourceType == SourceType.watchLater) {
                  final res = await UserHttp.toViewDel(aids: item.aid!);
                  if (res.isSuccess) {
                    mediaList.removeAt(index);
                  }
                } else {
                  final res = await FavHttp.favVideo(
                    resources: '${item.aid}:${item.type}',
                    delIds: '${args['mediaId']}',
                  );
                  if (res.isSuccess) {
                    mediaList.removeAt(index);
                    SmartDialog.showToast('取消收藏');
                  } else {
                    res.toast();
                  }
                }
              }
            : null,
      );
      if (plPlayerController.isFullScreen.value || showVideoSheet) {
        PageUtils.showVideoBottomSheet(
          context,
          child: plPlayerController.darkVideoPage
              ? Theme(data: ThemeUtils.darkTheme, child: panel())
              : panel(),
        );
      } else {
        childKey.currentState?.showBottomSheet(
          constraints: const BoxConstraints(),
          (context) => panel(),
        );
      }
    } else {
      getMediaList();
    }
  }

  bool isPortrait = true;

  bool get horizontalScreen => plPlayerController.horizontalScreen;

  bool get showVideoSheet =>
      !horizontalScreen && !isPortrait;

  @override
  late final RxString videoLabel = ''.obs;
  @override
  int? get timeLength => data.timeLength;
  @override
  BlockConfigMixin get blockConfig => plPlayerController;
  @override
  Player? get player => plPlayerController.videoPlayerController;
  @override
  bool get isFullScreen => plPlayerController.isFullScreen.value;
  @override
  bool get autoPlay => _autoPlay.value;
  set autoPlay(bool value) => _autoPlay.value = value;
  @override
  bool get preInitPlayer => plPlayerController.preInitPlayer;
  @override
  int get currPosInMilliseconds =>
      defaultST?.inMilliseconds ?? plPlayerController.positionInMilliseconds;
  @override
  Future<void> seekTo(Duration duration, {bool userInitiated = true}) =>
      plPlayerController.seekTo(duration, userInitiated: userInitiated);

  @override
  bool get canAutoSkip =>
      !plPlayerController.processing && !_playbackResume.hasUserTarget;

  @override
  Widget buildItem(Object item, Animation<double> animation) {
    final theme = ThemeUtils.theme;
    return Align(
      alignment: Alignment.centerLeft,
      child: SlideTransition(
        position: animation.drive(
          Tween<Offset>(
            begin: const Offset(-1.0, 0.0),
            end: Offset.zero,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: GestureDetector(
            onHorizontalDragUpdate: (DragUpdateDetails details) {
              if (details.delta.dx < 0) {
                onRemoveItem(listData.indexOf(item), item);
              }
            },
            child: SearchText(
              bgColor: theme.colorScheme.secondaryContainer.withValues(
                alpha: 0.8,
              ),
              textColor: theme.colorScheme.onSecondaryContainer,
              padding: const .symmetric(horizontal: 8, vertical: 4),
              fontSize: 14,
              text: item is SegmentModel
                  ? '跳过: ${item.segmentType.shortTitle}'
                  : '上次看到第${(item as int) + 1}P，点击跳转',
              onTap: (_) {
                if (item is int) {
                  try {
                    final part = ugcIntroCtr.videoDetail.value.pages![item];
                    ugcIntroCtr.onChangeEpisode(part);
                    SmartDialog.showToast('已跳至第${item + 1}P');
                  } catch (e) {
                    if (kDebugMode) debugPrint('$e');
                    SmartDialog.showToast('跳转失败');
                  }
                  onRemoveItem(listData.indexOf(item), item);
                } else if (item is SegmentModel) {
                  onSkip(item);
                  onRemoveItem(listData.indexOf(item), item);
                }
              },
            ),
          ),
        ),
      ),
    );
  }

  VideoItem findVideoByQa(int qa, {bool setCodecs = false}) {
    /// 根据currentVideoQa和currentDecodeFormats 重新设置videoUrl
    final allVideos = data.dash!.video!;
    final videoList = allVideos.where((i) => i.id == qa).toList();

    if (videoList.isEmpty) {
      final fallback = allVideos.first;
      currentVideoQa.value = VideoQuality.fromCode(fallback.id);
      return fallback;
    }

    final currentCodes = currentDecodeFormats.codes;
    VideoItem? bestVideo;
    int bestIndex = preferCodecs.length;
    for (final video in videoList) {
      final codecs = video.codecs!;
      if (currentCodes.any(codecs.startsWith)) {
        return video;
      }
      for (int i = 0; i < bestIndex; i++) {
        if (preferCodecs[i].codes.any(codecs.startsWith)) {
          bestIndex = i;
          bestVideo = video;
          break;
        }
      }
    }

    if (setCodecs) {
      if (bestIndex < preferCodecs.length) {
        currentDecodeFormats = preferCodecs[bestIndex];
      } else {
        currentDecodeFormats = VideoDecodeFormatType.fromString(
          videoList.first.codecs!,
        );
      }
    }

    return bestVideo ?? videoList.first;
  }

  /// 更新画质、音质
  void updatePlayer({bool fullscreen = false}) {
    final currentVideoQa = this.currentVideoQa.value;
    if (currentVideoQa == null) return;
    if (!_ownsPlayback) return;
    _autoPlay.value = true;
    if (plPlayerController.isCurrentVideoSource(bvid: bvid, cid: cid.value)) {
      playedTime = plPlayerController.videoPlayerController?.state.position;
    }
    plPlayerController
      ..isBuffering.value = false
      ..buffered.value = 0;

    firstVideo = findVideoByQa(currentVideoQa.code, setCodecs: true);
    videoUrl = VideoUtils.getCdnUrl(firstVideo.playUrls);

    /// 根据currentAudioQa 重新设置audioUrl
    if (currentAudioQa != null) {
      final firstAudio = data.dash!.audio!.firstWhere(
        (i) => i.id == currentAudioQa!.code,
        orElse: () => data.dash!.audio!.first,
      );
      audioUrl = VideoUtils.getCdnUrl(firstAudio.playUrls, isAudio: true);
    }

    _manualAddress.reset();
    playerInit(entry: fullscreen ? PlayEntry.fullscreen : PlayEntry.quality);
  }

  bool get _defaultRoutes => VideoUtils.customCDNUrl == null &&
      VideoUtils.cdnService == CDNService.backupUrl;

  bool get _canProbeTracks => data.dash != null && _defaultRoutes &&
      !VideoUtils.disableAudioCDN && audioUrl?.isNotEmpty == true;

  static List<({String url, int ms})>? _collectDurl(List<Durl> files) {
    if (files.isEmpty) return null;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final segments = <({String url, int ms})>[];
    for (final file in files) {
      final url = VideoUtils.getCdnUrl(file.playUrls);
      final ms = file.length ?? 0;
      if (!validMediaAddress(url, now) || (files.length > 1 && ms <= 0)) {
        return null;
      }
      segments.add((url: url, ms: ms));
    }
    return List.unmodifiable(segments);
  }

  String _noBackupReason() {
    if (data.dash == null) return '非 DASH';
    if (!_defaultRoutes) return '指定节点';
    if (videoUrl?.startsWith('https://') != true) return '非 HTTPS 主地址';
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final v = trackSummary(videoUrl!, firstVideo.playUrls, now);
    if (audioUrl?.isNotEmpty != true) return '视频 $v';
    if (VideoUtils.disableAudioCDN) return '视频 $v　音频固定';
    final audio = (data.dash!.audio ?? const <AudioItem>[])
        .where((a) => a.id == currentAudioQa?.code).take(1).expand((a) => a.playUrls);
    return '视频 $v　音频 ${trackSummary(audioUrl!, audio, now)}';
  }

  // Requery the same page and part only. Automatic retries stay on the
  // selected codec. V03 can retry another SDR codec at the very same quality.
  Future<NetworkSource?> refreshStartupTracks(
    DataSource active, bool Function() current, {
    void Function(NetworkSource, VideoItem, int?)? picked,
    void Function(String, int, int)? diagnosed,
    StartupTrackHistory? history,
    bool manual = false,
    String? Function()? currentFailure,
  }) async {
    if (!current()) return null;
    final selected = firstVideo;
    final audioId = currentAudioQa?.code;
    final language = currLang.value;
    final split = active.audioSource?.isNotEmpty == true;
    final routes = history ?? StartupTrackHistory();
    cancelPrediction();
    final result = await _getVideoUrl(manual && data.dash != null
        ? VideoQuality.high108060.code : selected.id);
    if (!current() || !identical(firstVideo, selected) ||
        audioId != currentAudioQa?.code || language != currLang.value) return null;
    // A separate audio/video failure may have arrived during the request.
    final failedTrack = currentFailure?.call();
    routes.opened(active.videoSource, active.audioSource, failedTrack: failedTrack);
    if (result case Success(:final response)) {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      Iterable<String> eligible(Iterable<String> urls, {bool audio = false}) {
        if (urls.isEmpty) return const <String>[];
        if (!_defaultRoutes || (audio && VideoUtils.disableAudioCDN)) {
          final url = VideoUtils.getCdnUrl(urls, isAudio: audio);
          return validMediaAddress(url, now) ? [url] : const <String>[];
        }
        return defaultMediaCandidates(urls, now);
      }

      final dash = response.dash;
      if (active.segments.isNotEmpty) {
        final files = response.durl;
        if (dash != null || split || files == null ||
            files.length != active.segments.length || response.quality != selected.id) {
          diagnosed?.call('分段不匹配', 0, 0);
          return null;
        }
        final parts = _collectDurl(files);
        if (parts == null || parts.indexed.any((entry) =>
            entry.$2.ms != active.segments[entry.$1].ms)) {
          diagnosed?.call('分段地址或时长无效', 0, 0);
          return null;
        }
        final first = parts.first.url;
        final same = parts.indexed.every((entry) =>
            entry.$2.url == active.segments[entry.$1].url);
        if (same && !routes.canReconnect(first, null, manual: manual)) {
          diagnosed?.call('已试尽', 1, 0);
          return null;
        }
        final pair = NetworkSource(videoSource: first, audioSource: null, segments: parts);
        diagnosed?.call('分段已选中', 1, 0);
        picked?.call(pair, selected, null);
        return pair;
      }
      final primary = <String, VideoItem>{};
      final alternate = <String, VideoItem>{};
      final sounds = <String, int>{};
      void note(String reason) => diagnosed?.call(
          reason, primary.length + alternate.length, sounds.length);
      if (dash == null) {
        final files = response.durl;
        if (split || files == null || files.length != 1 ||
            response.quality != selected.id) {
          note('无匹配视频');
          return null;
        }
        for (final url in eligible(files.single.playUrls)) {
          primary[url] = selected;
        }
      } else {
        final tracks = (dash.video ?? const <VideoItem>[])
            .where((v) => v.id == selected.id).toList();
        bool matches(VideoItem v) => v.codecid == selected.codecid &&
            v.codecs?.split('.').first == selected.codecs?.split('.').first;
        for (final v in tracks.where(matches)) {
          for (final url in eligible(v.playUrls)) {
            primary[url] = v;
          }
        }
        if (manual) {
          for (final codec in preferCodecs) {
            if (PixelRuntime.supported.isNotEmpty &&
                !PixelRuntime.supported.contains(codec.name)) continue;
            for (final v in tracks) {
              if (matches(v) || !codec.codes.any((v.codecs ?? '').startsWith)) continue;
              for (final url in eligible(v.playUrls)) {
                if (!primary.containsKey(url)) alternate[url] = v;
              }
            }
          }
        }
        if (primary.isEmpty && alternate.isEmpty && !tracks.any(matches)) {
          note('无匹配视频');
          return null;
        }
        if (split) {
          final audio = dash.audio ?? const <AudioItem>[];
          // Keep the active quality unless no usable track remains.
          for (final id in [
            if (audioId != null) audioId,
            for (final qa in const [AudioQuality.k192, AudioQuality.k132, AudioQuality.k64])
              if (qa.code != audioId && (audioId == null ||
                  qa.rank <= AudioQuality.fromCode(audioId).rank)) qa.code,
          ]) {
            for (final track in audio.where((a) => a.id == id)) {
              for (final url in eligible(track.playUrls, audio: true)) {
                sounds[url] = id;
              }
            }
            if (sounds.keys.any(routes.audioAvailable)) break;
          }
        }
      }
      if (primary.isEmpty && alternate.isEmpty) {
        note('无有效视频地址');
        return null;
      }
      if (split && sounds.isEmpty) {
        note('无有效音轨');
        return null;
      }
      (String, String?)? choose(Map<String, VideoItem> candidates) =>
          routes.choose(candidates.keys.toList(), sounds.keys.toList(),
              currentVideo: active.videoSource, currentAudio: active.audioSource,
              failedTrack: failedTrack);
      final choice = choose(primary) ?? choose(alternate);
      if (choice == null) {
        // A temporary stall may leave just one signed pair. Never cycle
        // between exhausted pairs or reconnect an explicitly failed track.
        if (primary.length == 1 && alternate.isEmpty && sounds.length <= 1 &&
            primary.containsKey(active.videoSource) &&
            (!split || sounds.containsKey(active.audioSource)) &&
            routes.canReconnect(active.videoSource, active.audioSource, manual: manual)) {
          note('单线路重连');
          final same = NetworkSource(videoSource: active.videoSource, audioSource: active.audioSource);
          picked?.call(same, selected, audioId);
          return same;
        }
        note('已试尽');
        return null;
      }
      final (video, sound) = choice;
      final pair = NetworkSource(videoSource: video, audioSource: sound);
      note(alternate.containsKey(video) ? '换编码' : '已选中');
      picked?.call(pair, (primary[video] ?? alternate[video])!, sounds[sound]);
      return pair;
    }
    diagnosed?.call('请求失败', 0, 0);
    throw StateError('play URL unavailable');
  }

  NetworkSource? _alternateSource() {
    final video = videoUrl;
    if (video == null || !video.startsWith('https://') ||
        data.dash == null || !_defaultRoutes) return null;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final other = alternateTrack(video, firstVideo.playUrls, now);
    final audio = audioUrl;
    var sound = audio;
    if (audio != null && audio.isNotEmpty && !VideoUtils.disableAudioCDN) {
      for (final track in data.dash!.audio ?? const <AudioItem>[]) {
        if (track.id != currentAudioQa?.code) continue;
        sound = alternateTrack(audio, track.playUrls, now);
        break;
      }
    }
    if (video == other && sound == audio) return null;
    return NetworkSource(videoSource: other, audioSource: sound);
  }

  Future<void>? initPlayerIfNeeded(bool autoFullScreenFlag, {VodRequest? request}) {
    final pending = _pendingTap;
    _awaitingTracks = false;
    cancelPendingTap();
    if (pending != null && _ownsPlayback && plPlayerController.visible &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      bindPlayer?.call();
      requestManualPlay(pending);
    }
    if (_networkBlocked) {
      PixelRuntime.playbackStep = '仅 Wi-Fi 自动播放，等待点击';
      return null;
    }
    if (_autoPlay.value ||
        (plPlayerController.preInitPlayer && !plPlayerController.processing) &&
            videoPlayerKey.currentState?.mounted == true) {
      return playerInit(
        autoFullScreenFlag: autoFullScreenFlag && _autoPlay.value,
        request: request,
      );
    }
    return null;
  }

  Future<void> playerInit({
    VodRequest? request,
    PlayEntry entry = PlayEntry.other,
    int? tapAt,
    bool? autoplay,
    bool autoFullScreenFlag = false,
  }) async {
    if (!_ownsPlayback) return;
    if (_networkBlocked && tapAt == null) return;
    tapAt ??= _tap;
    _tap = null;
    final manualTap = tapAt != null;
    if (videoUrl == null || audioUrl == null) {
      if (autoplay != null) _autoPlay.value = autoplay;
      await queryVideoUrl(autoFullScreenFlag: autoFullScreenFlag);
      return;
    }
    if (videoUrl!.isEmpty || (data.dash?.audio?.isNotEmpty == true && audioUrl!.isEmpty)) {
      _attempt?.finish(PlayOutcome.unavailable);
      videoUrl = audioUrl = null;
      _showPlaybackCover();
      SmartDialog.showToast('音视频地址不可用，请重新点击');
      return;
    }
    final revision = _sourceRevision;

    if (plPlayerController.videoPlayerController == null) {
      plPlayerController = PlPlayerController.ensureInstance();
    }
    if (!_ownsPlayback || revision != _sourceRevision) return;
    final seek =
        _playbackResume.pendingTarget ??
        defaultST ??
        playedTime ??
        getFirstSegment();
    defaultST = null;

    cancelBlockListener();
    final account = Accounts.get(AccountType.video);
    final mid = account.mid;
    final part = cid.value, bv = bvid;
    bool valid() => _ownsPlayback && revision == _sourceRevision &&
        cid.value == part && bvid == bv &&
        identical(account, Accounts.get(AccountType.video)) && account.mid == mid;
    if (PixelRuntime.enabled && (autoplay ?? _autoPlay.value) &&
        (_attempt == null || _attempt!.result != null)) {
      _attempt = PixelRuntime.beginAttempt(at: tapAt);
    }
    final openingAttempt = _attempt;
    if (manualTap || request != null) _attachFeed(openingAttempt);
    final manualAddress = manualTap ? _manualAddress.take(revision, cid.value) : null;
    openingAttempt?.addressReadyMs ??= request?.addressMs ?? manualAddress;
    final backup = _alternateSource();
    ({NetworkSource pair, VideoItem video, int? audio})? pending;
    await plPlayerController.setDataSource(
      NetworkSource(
        videoSource: videoUrl!,
        audioSource: _segments.isEmpty ? audioUrl : null,
        segments: _segments,
      ),
      request: request,
      attempt: openingAttempt,
      startupFallback: backup,
      earlyRenewal: (manualTap || openingAttempt?.feed != null) && _canProbeTracks,
      noBackup: backup == null ? _noBackupReason() : null,
      freshTracks: (active, current) async {
        bool live() => valid() && current();
        if (!live()) return null;
        final player = plPlayerController;
        final manual = player.manualStartupRetry;
        return refreshStartupTracks(active, live, history: player.startupHistory,
          manual: manual, currentFailure: () => player.startupFailedTrack,
          diagnosed: (reason, videos, audios) {
            if (live()) player.noteStartupSelection(reason, videos, audios);
          },
          picked: (pair, video, id) => pending = (pair: pair, video: video, audio: id),
        );
      },
      onFreshOpen: (pair) {
        if (!valid()) return;
        videoUrl = pair.videoSource;
        audioUrl = pair.audioSource ?? '';
        _segments = pair.segments;
        final choice = pending;
        pending = null;
        if (choice != null && identical(pair, choice.pair)) {
          final video = choice.video;
          if (!identical(firstVideo, video)) {
            firstVideo = video;
            final codec = VideoDecodeFormatType.values.firstWhereOrNull(
                (type) => type.codes.any((video.codecs ?? '').startsWith));
            if (codec != null) currentDecodeFormats = codec;
          }
          if (choice.audio != null) currentAudioQa = AudioQuality.fromCode(choice.audio!);
        }
      },
      renewPrepared: openingAttempt?.canRenew == true ? (current) async {
        if (!valid() || !current() || isQuerying || _attempt != openingAttempt) return;
        cancelPrediction();
        await queryVideoUrl(fromReset: true, retryCurrent: () =>
            valid() && current() && _attempt == openingAttempt);
      } : null,
      sourceValid: valid,
      cancelAdjacent: _cancelForAction,
      needsWifi: () => PlatformUtils.isMobile && Pref.autoPlayWifiOnly &&
          !_explicitPlay && !manualTap,
      onBlocked: () {
        if (!valid()) return;
        _networkBlocked = true;
        _showPlaybackCover();
      },
      entry: manualTap ? PlayEntry.manual
          : request != null ? PlayEntry.automatic : entry,
      tapAt: tapAt,
      priorAddressMs: manualAddress,
      videoBitsPerSecond: firstVideo.bandWidth,
      seekTo: seek,
      playbackResume: _playbackResume,
      duration: data.timeLength == null
          ? null
          : Duration(milliseconds: data.timeLength!),
      isVertical: isVertical.value,
      aid: aid,
      bvid: bvid,
      cid: cid.value,
      autoplay: autoplay ?? _autoPlay.value,
      epid: isUgc ? null : epId,
      seasonId: isUgc ? null : seasonId,
      pgcType: isUgc ? null : pgcType,
      videoType: videoType,
      onInit: () {
        if (!valid()) return;
        _bindCaptions();
        videoState.value = true;
      },
      width: firstVideo.width,
      height: firstVideo.height,
      autoFullScreenFlag: autoFullScreenFlag,
      rotate: _rotate,
    );

    if (valid() && plPlayerController.dataStatus.error) {
      // No player view is mounted on a failed first open. Restore a tappable
      // cover and obtain fresh addresses on the next explicit attempt.
      videoUrl = audioUrl = null;
      defaultST ??= seek;
      _showPlaybackCover();
      return;
    }

    // 检查 controller 是否已关闭，如果已关闭则跳过后续的资源加载操作
    // （播放信息、SponsorBlock 等），避免已销毁的 controller
    // 触发不必要的异步操作和 UI 更新
    if (!_ownsPlayback || revision != _sourceRevision || _networkBlocked) {
      if (kDebugMode) {
        debugPrint(
          '[VideoDetail] playerInit: controller is closed, skipping resource loading',
        );
      }
      return;
    }

    if (plPlayerController.enableBlock) {
      initSkip();
    }
    if (vttSubtitlesIndex.value == -1) {
      _queryPlayInfo();
    }
  }


  bool isQuerying = false;

  bool get _ownsPlayback =>
      !isClosed &&
      PlPlayerController.playOwner?.tag == heroTag;

  String? _lastQueryBvid;
  int? _lastQueryCid;

  final languages = Rxn<List<LanguageItem>>();
  final currLang = Rxn<String>();
  void setLanguage(String language) {
    if (currLang.value == language) return;
    if (!isLoginVideo) {
      SmartDialog.showToast('账号未登录');
      return;
    }
    currLang.value = language;
    queryVideoUrl(fromReset: true);
  }

  Future<LoadingState<PlayUrlModel>> _getVideoUrl(int quality) {
    return VideoHttp.videoUrl(
      cid: cid.value,
      bvid: bvid,
      qn: quality,
      epid: epId,
      seasonId: seasonId,
      tryLook: plPlayerController.tryLook,
      videoType: _actualVideoType ?? videoType,
      language: currLang.value,
    );
  }

  Future<void> _supplementVideoQualities(
    PlayUrlModel data, {
    required bool Function() current,
  }) async {
    final quality = data.missingVideoQualityBelowHighest;
    if (quality == -1) return;
    try {
      final result = await _getVideoUrl(quality)
          .timeout(const Duration(seconds: 3));
      if (!current() || !identical(this.data, data)) return;
      if (result case Success(:final response)) {
        data.dash!.video!.merge(response.dash?.video);
        data.syncVideoFormats();
      }
    } catch (_) {
      // A supplemental quality must never invalidate the primary streams.
    }
  }

  // 视频链接
  Future<void> queryVideoUrl({
    bool fromReset = false,
    bool reinitializePlayer = true,
    bool Function()? retryCurrent,
    bool autoFullScreenFlag = false,
  }) async {
    if (isQuerying) {
      return;
    }
    isQuerying = true;
    _awaitingTracks = reinitializePlayer && retryCurrent == null;
    _manualAddress.reset();
    final revision = _sourceRevision;
    try {
      if (_lastQueryBvid != bvid || _lastQueryCid != cid.value) {
        // 跨视频/分P时重置画质缓存，确保根据半屏/全屏设置重新选择默认画质。
        // resetTempSettings 在 setDataSource 中执行（HTTP 请求之后），
        // 此处提前重置使得 cacheVideoQa == null 分支能正确初始化。
        if (PlatformUtils.isMobile || Platform.isLinux) {
          plPlayerController.cacheVideoQa = null;
        }
        _lastQueryBvid = bvid;
        _lastQueryCid = cid.value;
      }
      await _queryVideoUrl(fromReset, autoFullScreenFlag, reinitializePlayer, retryCurrent);
    } catch (_) {
      if (revision == _sourceRevision) {
        _attempt?.finish(PlayOutcome.failed);
        if (_ownsPlayback) {
          if (_awaitingTracks && reinitializePlayer) _showPlaybackCover();
          PixelRuntime.playbackIssue = 'V00 地址或轨道处理';
          SmartDialog.showToast('V00 播放地址或轨道处理异常');
        }
      }
      rethrow;
    } finally {
      if (revision == _sourceRevision) {
        isQuerying = false;
        _awaitingTracks = false;
        cancelPendingTap();
      }
    }
  }

  @pragma('vm:prefer-inline')
  Future<void> _queryVideoUrl(
    bool fromReset,
    bool autoFullScreenFlag,
    bool reinitializePlayer,
    bool Function()? retryCurrent,
  ) async {
    final revision = _sourceRevision;
    final requestedBvid = bvid;
    final requestedCid = cid.value;
    final recordingMid = Accounts.get(AccountType.heartbeat).mid;
    final videoAccount = Accounts.get(AccountType.video);
    final videoMid = videoAccount.mid;
    bool isCurrent() =>
        (retryCurrent == null || retryCurrent()) &&
        _ownsPlayback &&
        revision == _sourceRevision &&
        requestedBvid == bvid &&
        requestedCid == cid.value &&
        recordingMid == Accounts.get(AccountType.heartbeat).mid &&
        identical(videoAccount, Accounts.get(AccountType.video)) && videoMid == videoAccount.mid;
    if (!isCurrent()) return;
    final start = PixelRuntime.elapsed;
    if (reinitializePlayer) PixelRuntime.startCheck('请求播放地址');
    final wantsPlayback = _explicitPlay ||
        _episodePlayback.wantsPlayback(enabled: Pref.autoPlayEnable) ||
        (_autoPlayNetworkChecked && _autoPlay.value);
    if (retryCurrent == null && PixelRuntime.enabled && reinitializePlayer && wantsPlayback) {
      _attempt?.finish(PlayOutcome.replaced);
      _attempt = PixelRuntime.beginAttempt(at: _switchAt ?? _tap, switching: _switchAt != null);
      _attachFeed(_attempt);
    }
    _switchAt = null;
    final attempt = _attempt;
    bool stillOwned() {
      if (isCurrent()) return true;
      attempt?.finish(PlayOutcome.abandoned);
      return false;
    }
    int? addressMs;
    bool addressTimedOut = false;
    Future<LoadingState<PlayUrlModel>> address() async {
      final sent = PixelRuntime.elapsed;
      try {
        final key = _next.busy ? _predictionKey(requestedBvid, requestedCid, epId) : null;
        if (retryCurrent == null && key != null && _next.readyFor(key, sent) &&
            _link != null && _continuing && _autoPlay.value) {
          final link = await PixelRuntime.predictionLink();
          if (!stillOwned()) return const Error('已切换视频');
          final cached = link != null && link == _link && _continuing && _autoPlay.value
              ? _next.take(_predictionKey(requestedBvid, requestedCid, epId), PixelRuntime.elapsed)
              : null;
          if (cached != null && _usable(cached)) {
            cancelPrediction(hit: true);
            PixelRuntime.hits++;
            attempt?.prepared = true;
            attempt?.validationMs = PixelRuntime.elapsed - sent;
            return Success(cached);
          }
          cancelPrediction();
        } else if (_next.busy) {
          cancelPrediction();
        }
        final response = await _getVideoUrl(VideoQuality.high108060.code)
            .timeout(const Duration(seconds: 12), onTimeout: () {
              addressTimedOut = true;
              return const Error('V04 播放地址请求超时，点击封面重试');
            });
        addressMs = PixelRuntime.elapsed - sent;
        attempt?.addressReadyMs = addressMs;
        return response;
      } catch (e) {
        // The network check may still be pending when signing the request fails.
        return Error(e.toString());
      }
    }

    // The metadata request always asks for the same SDR ladder. Only select
    // quality / start the player after checking the network and source owner.
    final overlap = PixelRuntime.enabled && reinitializePlayer &&
        _autoPlay.value && !Pref.autoPlayWifiOnly;
    final earlyAddress = overlap ? address() : null;
    if (overlap && plPlayerController.videoPlayerController == null) {
      PixelEngine.instance.onRequest();
    }
    bool? netIsWiFi;
    if (PlatformUtils.isMobile ||
        Platform.isLinux ||
        plPlayerController.cacheVideoQa == null) {
      netIsWiFi = await ConnectivityUtils.wifiStatus
          .timeout(const Duration(milliseconds: 750), onTimeout: () => null);
      if (!stillOwned()) return;
      attempt?.link = netIsWiFi == true ? 'Wi-Fi' : netIsWiFi == false ? '非 Wi-Fi' : '未知';
      if (!_autoPlayNetworkChecked) {
        _autoPlayNetworkChecked = true;
        final wifiOnly = PlatformUtils.isMobile && Pref.autoPlayWifiOnly;
        _networkBlocked = !_explicitPlay && wifiOnly && netIsWiFi != true;
        if (_networkBlocked) {
          attempt?.finish(PlayOutcome.blocked);
          cancelPrediction();
        }
        if (_explicitPlay || _episodePlayback.allow(
          enabled: Pref.autoPlayEnable,
          wifiOnly: wifiOnly,
          wifi: netIsWiFi,
        )) {
          if (!_autoPlay.value) bindPlayer?.call();
          _autoPlay.value = true;
        } else {
          _showPlaybackCover();
        }
      }
      final isWiFi = netIsWiFi ?? !PixelRuntime.enabled;
      if (plPlayerController.cacheVideoQa == null) {
        final fsQa = isWiFi ? Pref.defaultVideoQa : Pref.defaultVideoQaCellular;
        final halfScreenQa = Pref.defaultVideoQaHalfScreen;
        plPlayerController
          // 半屏与蜂窝是两个正交的画质上限，同时命中取较低者（docs/adr/0002）
          ..cacheVideoQa =
              !plPlayerController.isFullScreen.value && halfScreenQa != null
              ? min(halfScreenQa, fsQa)
              : fsQa
          ..cacheAudioQa = isWiFi
              ? Pref.defaultAudioQa
              : Pref.defaultAudioQaCellular;
      }
      preferCodecs = isWiFi ? Pref.preferCodecs : Pref.preferCodecsCellular;
    }

    if (!stillOwned()) return;
    if (PixelRuntime.enabled) PixelRuntime.warmCodecs();
    if (!overlap && PixelRuntime.enabled && reinitializePlayer && _autoPlay.value &&
        plPlayerController.videoPlayerController == null) {
      PixelEngine.instance.onRequest();
    }
    final urlFuture = earlyAddress ?? address();
    final playInfoFuture = _getPlayInfo();
    if (plPlayerController.enableSponsorBlock && isBlock && !fromReset) {
      querySponsorBlock(bvid: bvid, cid: cid.value);
    }
    final result = await urlFuture;
    if (!stillOwned()) return;
    final VodRequest? request = PixelRuntime.enabled && _autoPlay.value &&
        result is Success && (addressMs != null || attempt?.prepared == true)
        ? (start: start, addressMs: addressMs)
        : null;

    if (PixelRuntime.enabled && !_autoPlay.value && result is Success &&
        addressMs != null && reinitializePlayer) {
      _manualAddress.save(revision, requestedCid, addressMs!);
    }
    PlayInfoData? resumeInfo;
    if (result is Success &&
        !_initialProgressSelected &&
        recordingMid != videoMid &&
        defaultST == null &&
        args['progress'] == null &&
        playedTime == null) {
      final wait = PixelRuntime.elapsed;
      PixelRuntime.playbackStep = '读取观看进度';
      // A slow optional progress request must not indefinitely block a valid URL.
      try {
        resumeInfo = (await playInfoFuture.timeout(const Duration(seconds: 3))).dataOrNull;
      } on TimeoutException {
        if (stillOwned()) {
          // _queryPlayInfo can still use the late response for subtitles,
          // but must never switch to an old account's part after playback starts.
          continuePlayingPart = false;
          PixelRuntime.progressTimeouts++;
          PixelRuntime.playbackIssue = '进度超时';
        }
      }
      attempt?.progressMs = PixelRuntime.elapsed - wait;
      if (!stillOwned()) return;
    }

    if (result case Success(:final response)) {
      if (reinitializePlayer) PixelRuntime.playbackStep = '选择音视频轨道';
      data = response;
      final missing = response.missingVideoQualityBelowHighest;
      final defer = PixelRuntime.enabled && missing > 0 &&
          PixelPolicy.canDeferQuality(
            plPlayerController.cacheVideoQa,
            response.dash?.video?.availableVideoQualities ?? const <int>{},
            missing,
          );
      if (missing > 0 && !defer) {
        final wait = PixelRuntime.elapsed;
        await _supplementVideoQualities(response, current: isCurrent);
        attempt?.supplementMs = PixelRuntime.elapsed - wait;
      }
      if (!stillOwned()) return;

      languages.value = data.language?.items;
      currLang.value = data.curLanguage;

      if (!_initialProgressSelected) {
        final progress = args.remove('progress');
        if (progress != null) {
          defaultST = Duration(milliseconds: progress);
        } else if (defaultST == null && playedTime == null) {
          if (recordingMid == videoMid) {
            defaultST = _resolvePlayUrlStartTime(
              lastPlayTime: data.lastPlayTime,
              lastPlayCid: data.lastPlayCid,
            );
          } else if (resumeInfo != null) {
            defaultST = _resolvePlayUrlStartTime(
              lastPlayTime: resumeInfo.lastPlayTime ?? 0,
              lastPlayCid: resumeInfo.lastPlayCid,
            );
            if (defaultST != null) {
              _playbackResume = PlaybackResume(defaultST!);
            }
          }
        }
        _initialProgressSelected = true;
      }

      if (!isUgc && !fromReset && plPlayerController.enablePgcSkip) {
        if (data.clipInfoList case final clipInfoList?) {
          resetBlock();
          handleSBData(clipInfoList);
        }
      }

      if (data.acceptDesc?.contains('试看') == true) {
        SmartDialog.showToast(
          '该视频为专属视频，仅提供试看',
          displayTime: const Duration(seconds: 3),
        );
      }
      final dash = data.dash;
      _segments = const [];
      if (dash == null) {
        if (data.durl case final durl?) {
          final parts = _collectDurl(durl);
          if (parts == null || data.quality == null) {
            videoUrl = audioUrl = null;
            attempt?.finish(PlayOutcome.unavailable);
            SmartDialog.showToast('视频分段地址或时长无效');
            _showPlaybackCover();
            return;
          }
          if (parts.length > 1) _segments = parts;
          videoUrl = parts.first.url;
          audioUrl = '';

          // 实际为FLV/MP4格式，但已被淘汰，这里仅做兜底处理
          final videoQuality = VideoQuality.fromFormat(
            data.quality!,
            data.supportFormats,
          );
          firstVideo = VideoItem(
            id: data.quality!,
            baseUrl: videoUrl,
            codecs: 'avc1',
            quality: videoQuality,
          );
          _setVideoHeight();
          currentDecodeFormats = VideoDecodeFormatType.AVC;
          currentVideoQa.value = videoQuality;
          if (reinitializePlayer) {
            await initPlayerIfNeeded(autoFullScreenFlag, request: request);
          } else {
            if (plPlayerController.enableSponsorBlock &&
                segmentList.isNotEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                initSkip();
              });
            }
          }
          return;
        } else {
          attempt?.finish(PlayOutcome.unavailable);
          SmartDialog.showToast('视频资源不存在');
          _showPlaybackCover();
          return;
        }
      }

      final video = dash.video;
      if (video == null || video.isEmpty) {
        attempt?.finish(PlayOutcome.unavailable);
        SmartDialog.showToast('暂无可用的 SDR 视频流（最高 1080p60）');
        _showPlaybackCover();
        return;
      }
      if (PixelRuntime.enabled) {
        preferCodecs = PixelPolicy.order(preferCodecs, PixelRuntime.supported);
      }
      final cacheVideoQa = plPlayerController.cacheVideoQa!;
      final (
        int targetQuality,
        FormatItem targetFormat,
        VideoDecodeFormatType targetDecode,
        VideoItem targetVideo,
      ) = VideoUtils.findTargetVideo(
        video,
        cacheVideoQa,
        video.availableVideoQualities.toList(),
        response.supportFormats!,
        preferCodecs,
      );
      firstVideo = targetVideo;
      currentDecodeFormats = targetDecode;
      currentVideoQa.value = VideoQuality.fromCode(targetQuality);
      _setVideoHeight();
      videoUrl = VideoUtils.getCdnUrl(firstVideo.playUrls);

      AudioItem? firstAudio;
      final audioList = dash.audio;
      if (audioList != null && audioList.isNotEmpty) {
        firstAudio = VideoUtils.findTargetAudio(
          audioList,
          plPlayerController.cacheAudioQa,
        );
        audioUrl = VideoUtils.getCdnUrl(firstAudio.playUrls, isAudio: true);
        currentAudioQa = AudioQuality.fromCode(firstAudio.id);
      } else {
        audioUrl = '';
      }
      if (reinitializePlayer) {
        await initPlayerIfNeeded(autoFullScreenFlag, request: request);
      }
      if (defer && isCurrent() && identical(data, response)) {
        unawaited(plPlayerController.afterVideoStart(() {
          if (isCurrent() && identical(data, response)) {
            unawaited(_supplementVideoQualities(response, current: isCurrent));
          }
        }));
      }
      if (!reinitializePlayer) {
        if (plPlayerController.enableSponsorBlock && segmentList.isNotEmpty) {
          // 等待播放器就绪
          WidgetsBinding.instance.addPostFrameCallback((_) {
            initSkip();
          });
        }
      }
    } else {
      PixelRuntime.playbackIssue = addressTimedOut
          ? 'V04 播放地址超时' : 'V00 播放地址请求失败';
      _showPlaybackCover();
      attempt?.finish(PlayOutcome.failed);
      result.toast();
    }
  }

  late final List<PostSegmentModel> postList = <PostSegmentModel>[];
  void onBlock(BuildContext context) {
    if (postList.isEmpty) {
      postList.add(
        PostSegmentModel(
          segment: Pair(
            first: 0,
            second: plPlayerController.positionInMilliseconds / 1000,
          ),
          category: SegmentType.sponsor,
          actionType: ActionType.skip,
        ),
      );
    }
    if (plPlayerController.isFullScreen.value || showVideoSheet) {
      final child = PostPanel(
        enableSlide: false,
        videoDetailController: this,
        plPlayerController: plPlayerController,
      );
      PageUtils.showVideoBottomSheet(
        context,
        child: plPlayerController.darkVideoPage
            ? Theme(data: ThemeUtils.darkTheme, child: child)
            : child,
      );
    } else {
      childKey.currentState?.showBottomSheet(
        constraints: const BoxConstraints(),
        (context) => PostPanel(
          videoDetailController: this,
          plPlayerController: plPlayerController,
        ),
      );
    }
  }

  RxList<Subtitle> subtitles = RxList<Subtitle>();
  final Map<int, SubtitleData> _captionCache = {};
  late final RxInt vttSubtitlesIndex = (-1).obs;
  late final RxBool showVP = Pref.showViewPointsOverlay.obs;
  late final RxList<ViewPointSegment> viewPointList = <ViewPointSegment>[].obs;

  final RxInt vttSecondarySubtitlesIndex = 0.obs;
  Player? _captionPlayer;
  int _primaryRevision = 0, _secondaryRevision = 0, _captionSession = 0;
  int? _pendingPrimary;

  void _detachCaptions() {
    _captionPlayer = null;
    _captionSession++;
    _primaryRevision++;
    _secondaryRevision++;
    _pendingPrimary = null;
  }

  void _bindCaptions() {
    final output = player;
    if (output == null || identical(output, _captionPlayer)) return;
    // A shared texture can come back from another page with both tracks set.
    // A quality change on this page keeps the existing selection and cues.
    _detachCaptions();
    _captionPlayer = output;
    unawaited(output.setCaptions(null));
    unawaited(output.setCaptions(null, secondary: true));
    // Reflect the empty output until the restored tracks actually load.
    final primary = vttSubtitlesIndex.value;
    final secondary = vttSecondarySubtitlesIndex.value;
    if (primary > 0) vttSubtitlesIndex.value = 0;
    if (secondary > 0) vttSecondarySubtitlesIndex.value = 0;
    if (primary > 0) unawaited(setSubtitle(primary));
    if (secondary > 0) unawaited(setSecondarySubtitle(secondary));
  }

  void resumeCaptions() {
    if (!_ownsPlayback ||
        !plPlayerController.isCurrentVideoSource(bvid: bvid, cid: cid.value)) {
      return;
    }
    _bindCaptions();
    if (vttSubtitlesIndex.value == -1) unawaited(_queryPlayInfo());
  }

  Future<SubtitleData?> _readSubtitle(String path, String fileName) async {
    if (!SubtitleUtils.isJson(fileName)) return (isData: false, id: path);
    final session = _captionSession;
    final buffer = StringBuffer();
    await for (final chunk in File(path).openRead().transform(utf8.decoder)) {
      if (isClosed || session != _captionSession) return null;
      buffer.write(chunk);
    }
    final vtt = await compute<List, String>(
      SubtitleUtils.json2Vtt,
      jsonDecode(buffer.toString())['body'],
    );
    if (isClosed || session != _captionSession) return null;
    return (isData: true, id: vtt);
  }

  Future<void> importSubtitle(String path, String name) async {
    final session = _captionSession;
    final data = await _readSubtitle(path, name);
    if (!_ownsPlayback || session != _captionSession || data == null) return;
    final index = subtitles.length;
    _captionCache[index] = data;
    subtitles.add(Subtitle(id: null, lan: '', lanDoc: name.split('.').first));
    await setSubtitle(index + 1);
  }

  Future<void> setSubtitle(int index) => _selectCaption(index, secondary: false);

  Future<void> setSecondarySubtitle(int index) =>
      _selectCaption(index, secondary: true);

  Future<void> _selectCaption(int index, {required bool secondary}) async {
    final output = _captionPlayer;
    if (output == null || index < 0 || index > subtitles.length) return;
    bool conflict() => secondary && index > 0 &&
        (index == vttSubtitlesIndex.value || index == _pendingPrimary);
    if (conflict()) return;
    final revision = secondary ? ++_secondaryRevision : ++_primaryRevision;
    if (!secondary) _pendingPrimary = index;
    final session = _captionSession;
    final part = cid.value;
    final bv = bvid;
    bool current() =>
        _ownsPlayback && !output.disposed &&
        session == _captionSession && part == cid.value && bv == bvid &&
        identical(player, output) && !conflict() &&
        revision == (secondary ? _secondaryRevision : _primaryRevision);
    try {
      final data = index == 0 ? null : await resolveSubtitle(index - 1);
      if (!current()) return;
      if (index > 0 && data == null) {
        SmartDialog.showToast('字幕加载失败');
        return;
      }
      if (!secondary && index > 0 && index == vttSecondarySubtitlesIndex.value) {
        await setSecondarySubtitle(0);
        if (!current()) return;
      }
      final source = data == null
          ? null
          : data.isData ? 'memory://${data.id}' : data.id;
      final applied = await output.setCaptions(
        source,
        secondary: secondary,
        stillCurrent: current,
      );
      if (!current()) return;
      if (!applied) {
        SmartDialog.showToast('无法读取字幕，请检查文件格式');
        return;
      }
      (secondary ? vttSecondarySubtitlesIndex : vttSubtitlesIndex).value = index;
    } finally {
      if (!secondary && revision == _primaryRevision) _pendingPrimary = null;
    }
  }

  /// Playback and export share one cache, scoped to the current episode.
  Future<SubtitleData?> resolveSubtitle(int index) async {
    if (index < 0 || index >= subtitles.length || isClosed) return null;
    final item = subtitles[index];
    final session = _captionSession;
    var data = _captionCache[index];
    try {
      if (data == null) {
        if (item is LocalSubtitle) {
          data = await _readSubtitle(item.path, PathUtils.subtitleExt);
        } else if (item.subtitleUrl case final url? when url.isNotEmpty) {
          final result = await VideoHttp.getSubtitles(url);
          if (result != null) data = (isData: true, id: result);
        }
      }
      if (isClosed || session != _captionSession || index >= subtitles.length ||
          !identical(item, subtitles[index]) || data == null) {
        return null;
      }
      return _captionCache[index] = data;
    } catch (_) {
      return null;
    }
  }

  // interactive video
  int? graphVersion;
  EdgeInfoData? steinEdgeInfo;
  late final RxBool showSteinEdgeInfo = false.obs;

  Future<void> getSteinEdgeInfo([int? edgeId]) async {
    steinEdgeInfo = null;
    try {
      final res = await Request().get(
        '/x/stein/edgeinfo_v2',
        queryParameters: {
          'bvid': bvid,
          'graph_version': graphVersion,
          'edge_id': ?edgeId,
        },
      );
      if (res.data['code'] == 0) {
        steinEdgeInfo = EdgeInfoData.fromJson(res.data['data']);
      } else {
        if (kDebugMode) {
          debugPrint('getSteinEdgeInfo error: ${res.data['message']}');
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('getSteinEdgeInfo: $e');
    }
  }

  late bool continuePlayingPart = Pref.continuePlayingPart;

  Duration? _resolvePlayUrlStartTime({
    required int lastPlayTime,
    required int? lastPlayCid,
  }) {
    return lastPlayTime > 0 && _canUseLastPlayTime(lastPlayCid)
        ? Duration(milliseconds: lastPlayTime)
        : null;
  }

  bool _canUseLastPlayTime(int? lastPlayCid) {
    if (lastPlayCid != null && lastPlayCid != 0) {
      return lastPlayCid == cid.value;
    }
    // PGC/PUGV progress can come from watch_progress without last_play_cid.
    return (_actualVideoType ?? videoType) != VideoType.ugc;
  }

  Future<LoadingState<PlayInfoData>> _getPlayInfo() {
    final mid = Accounts.get(AccountType.heartbeat).mid;
    if (_playInfoMid != mid) _playInfo.clear();
    _playInfoMid = mid;
    return _playInfo.getOrStart(
      () => Future<LoadingState<PlayInfoData>>.sync(() => VideoHttp.playInfo(
        bvid: bvid,
        cid: cid.value,
        seasonId: seasonId,
        epId: epId,
      )).catchError((Object e) => Error(e.toString())),
      (result) => result is Success,
    );
  }

  int? _pendingInfoSession;

  Future<void> _queryPlayInfo() async {
    final session = _captionSession;
    if (session == _pendingInfoSession) return;
    _pendingInfoSession = session;
    try {
      await _loadPlayInfo(session);
    } finally {
      if (_pendingInfoSession == session) _pendingInfoSession = null;
    }
  }

  Future<void> _loadPlayInfo(int session) async {
    final revision = _sourceRevision;
    final requestedCid = cid.value;
    final requestedBvid = bvid;
    final recordingMid = Accounts.get(AccountType.heartbeat).mid;
    bool isCurrent() =>
        _ownsPlayback && session == _captionSession &&
        revision == _sourceRevision &&
        requestedCid == cid.value &&
        requestedBvid == bvid &&
        recordingMid == Accounts.get(AccountType.heartbeat).mid &&
        plPlayerController.isCurrentVideoSource(
          bvid: requestedBvid,
          cid: requestedCid,
        );
    final res = await _getPlayInfo();
    if (!isCurrent()) return;
    if (plPlayerController.showViewPoints) {
      viewPointList.clear();
    }
    if (res case Success(:final response)) {
      // interactive video
      if (isUgc && graphVersion == null) {
        try {
          if (ugcIntroCtr.videoDetail.value.rights?.isSteinGate == 1) {
            graphVersion = response.interaction?.graphVersion;
            getSteinEdgeInfo();
          }
        } catch (e) {
          if (kDebugMode) debugPrint('handle stein: $e');
        }
      }

      if (isUgc && continuePlayingPart) {
        continuePlayingPart = false;
        final lastCid = response.lastPlayCid;
        if (lastCid != null && lastCid != 0 && lastCid != cid.value) {
          try {
            final pages = ugcIntroCtr.videoDetail.value.pages;
            if (pages != null && pages.length > 1) {
              final index = pages.indexWhere((item) => item.cid == lastCid);
              if (index != -1) {
                onAddItem(index);
              }
            }
          } catch (_) {}
        }
      }

      if (!isCurrent()) return;
      if (plPlayerController.showViewPoints &&
          response.viewPoints?.firstOrNull?.type == 2) {
        try {
          final duration = (data.timeLength! / 1000);
          viewPointList.value = response.viewPoints!
              .map((e) => e.toSegment(duration))
              .toList();
        } catch (_) {}
      }

      if (response.subtitle?.subtitles case final sub? when (sub.isNotEmpty)) {
        _setSubtitle(sub);
      } else if (!Accounts.heartbeat.isLogin) {
        final res = await DmGrpc.dmView(aid, cid.value);
        if (!isCurrent()) return;
        if (res case Success(:final response)) {
          if (DmGrpc.dmViewToSubtitle(response) case final sub?
              when (sub.isNotEmpty)) {
            _setSubtitle(sub);
          }
        } else {
          res.toast();
        }
      }
    }
    if (isCurrent() && vttSubtitlesIndex.value == -1) vttSubtitlesIndex.value = 0;
  }

  Future<void> _setSubtitle(List<Subtitle> sub) async {
    if (!_ownsPlayback) return;
    if (subtitles.isNotEmpty) {
      // A manual import completed before the server returned its list.
      subtitles.addAll(sub);
      return;
    }
    final session = _captionSession;
    final revision = _primaryRevision;
    subtitles.value = List.of(sub);
    final idx = switch (Pref.subtitlePreferenceV2) {
      .off => 0,
      .on => 1,
      .withoutAi => sub.first.lan.startsWith('ai') ? 0 : 1,
      .auto =>
        !sub.first.lan.startsWith('ai') ||
                (PlatformUtils.isMobile &&
                    (await PixelVolume.read())?.silent == true)
            ? 1
            : 0,
    };
    if (_ownsPlayback && session == _captionSession &&
        revision == _primaryRevision &&
        identical(subtitles.firstOrNull, sub.firstOrNull)) {
      await setSubtitle(idx);
    }
  }

  void updateMediaListHistory(int aid) {
    if (args['sortField'] != null) {
      VideoHttp.medialistHistory(
        desc: _listOrder.isDesc ? 1 : 0,
        oid: aid,
        upperMid: args['mediaId'],
      );
    }
  }

  void makeHeartBeat() {
    if (plPlayerController.enableHeart &&
        !plPlayerController.playerStatus.isCompleted &&
        playedTime != null) {
      try {
        plPlayerController.makeHeartBeat(
          data.timeLength != null
              ? (data.timeLength! - playedTime!.inMilliseconds).abs() <= 1000
                    ? -1
                    : playedTime!.inSeconds
              : playedTime!.inSeconds,
          type: HeartBeatType.completed,
          isManual: true,
          playbackResume: _playbackResume,
          aid: aid,
          bvid: bvid,
          cid: cid.value,
          epid: isUgc ? null : epId,
          seasonId: isUgc ? null : seasonId,
          pgcType: isUgc ? null : pgcType,
          videoType: videoType,
        );
      } catch (_) {}
    }
  }

  @override
  void onClose() {
    leavePlayback();
    // 页面 pop 后 GetX 才延迟触发 onClose，此时播放器单例可能已被下层视频页
    // 重新接管（didPopNext -> playerInit 恢复播放）；仅当单例仍持有本页内容时
    // 才暂停，否则会与下层页面的恢复播放竞速
    if (plPlayerController.isCurrentVideoSource(bvid: bvid, cid: cid.value)) {
      plPlayerController.pause();
    }
    cancelBlockListener();
    if (plPlayerController.onFullScreenChanged == _handleFullScreen) {
      plPlayerController.onFullScreenChanged = null;
    }
    cid.close();
    introScrollCtr?.dispose();
    introScrollCtr = null;
    tabCtr.dispose();
    _scrollCtr?.dispose();
    animController
      ?..removeListener(_animListener)
      ..dispose();
    subtitles.clear();
    _captionCache.clear();
    super.onClose();
  }

  void onReset({bool isStein = false}) {
    _choices.reserve();
    _manualChoice = null;
    _deferredEnd = null;
    _attempt?.finish(PlayOutcome.replaced);
    _attempt = null;
    _explicitPlay = false;
    _awaitingTracks = false;
    cancelPendingTap();
    _tap = null;
    _lastSecond = -1;
    _budget = PredictionBudget();
    playedTime = null;
    _sourceRevision++;
    _manualAddress.reset();
    _autoPlayNetworkChecked = false;
    _networkBlocked = false;
    if (_ownsPlayback) plPlayerController.beginEpisodeChange();
    isQuerying = false;
    _playInfo.clear();
    _initialProgressSelected = false;
    _playbackResume = PlaybackResume();
    defaultST = null;
    videoUrl = null;
    audioUrl = null;
    _segments = const [];

    // subtitle
    _detachCaptions();
    subtitles.clear();
    vttSubtitlesIndex.value = -1;
    vttSecondarySubtitlesIndex.value = 0;
    _captionCache.clear();

    if (plPlayerController.showViewPoints) {
      viewPointList.clear();
    }
    if (blockConfig.enableBlock) {
      resetBlock();
    }

    // language
    languages.value = null;
    currLang.value = null;

    // interactive video
    if (!isStein) {
      graphVersion = null;
    }
    steinEdgeInfo = null;
    showSteinEdgeInfo.value = false;
  }

  void showNoteList(BuildContext context) {
    String? title;
    try {
      title = ugcIntroCtr.videoDetail.value.title;
    } catch (_) {}
    if (plPlayerController.isFullScreen.value || showVideoSheet) {
      final child = NoteListPage(
        oid: aid,
        enableSlide: false,
        heroTag: heroTag,
        isStein: graphVersion != null,
        title: title,
      );
      PageUtils.showVideoBottomSheet(
        context,
        child: plPlayerController.darkVideoPage
            ? Theme(data: ThemeUtils.darkTheme, child: child)
            : child,
      );
    } else {
      childKey.currentState?.showBottomSheet(
        constraints: const BoxConstraints(),
        (context) => NoteListPage(
          oid: aid,
          heroTag: heroTag,
          isStein: graphVersion != null,
          title: title,
        ),
      );
    }
  }

  @pragma('vm:notify-debugger-on-exception')
  bool onSkipSegment() {
    try {
      if (plPlayerController.enableBlock) {
        if (listData.lastOrNull case final SegmentModel item) {
          onSkip(item);
          onRemoveItem(listData.indexOf(item), item);
          return true;
        }
      }
    } catch (e, s) {
      Utils.reportError(e, s);
    }
    return false;
  }

  void editPlayUrl() {
    String videoUrl = this.videoUrl ?? '';
    String audioUrl = this.audioUrl ?? '';
    Widget textField({
      required String label,
      required String initialValue,
      required ValueChanged<String> onChanged,
    }) => TextFormField(
      minLines: 1,
      maxLines: 3,
      onChanged: onChanged,
      initialValue: initialValue,
      decoration: InputDecoration(
        label: Text(label),
        border: const OutlineInputBorder(),
      ),
    );
    showDialog(
      context: Get.context!,
      builder: (context) => AlertDialog(
        constraints: Style.dialogFixedConstraints,
        title: const Text('播放地址'),
        content: Column(
          spacing: 20,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            textField(
              label: 'Video Url',
              initialValue: videoUrl,
              onChanged: (value) => videoUrl = value,
            ),
            textField(
              label: 'Audio Url',
              initialValue: audioUrl,
              onChanged: (value) => audioUrl = value,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Get.back();
              if (this.videoUrl != videoUrl || this.audioUrl != audioUrl) {
                _segments = const [];
              }
              this.videoUrl = videoUrl;
              this.audioUrl = audioUrl;
              playerInit();
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  ThemeData get theme => ThemeUtils.theme;

  @pragma('vm:notify-debugger-on-exception')
  Future<void> onCast() async {
    SmartDialog.showLoading();
    final res = await VideoHttp.tvPlayUrl(
      cid: cid.value,
      objectId: epId ?? aid,
      playurlType: epId != null ? 2 : 1,
      qn: currentVideoQa.value?.code,
    );
    SmartDialog.dismiss();
    if (res case Success(:final response)) {
      final first = response.durl?.firstOrNull;
      if (first == null || first.playUrls.isEmpty) {
        SmartDialog.showToast('不支持投屏');
        return;
      }
      final url = VideoUtils.getCdnUrl(first.playUrls);

      String? title;
      try {
        if (isUgc) {
          title = Get.find<UgcIntroController>(
            tag: heroTag,
          ).videoDetail.value.title;
        } else {
          title = Get.find<PgcIntroController>(
            tag: heroTag,
          ).videoDetail.value.title;
        }
      } catch (_) {}
      if (kDebugMode) {
        debugPrint(title);
      }
      Get.toNamed(
        '/dlna',
        parameters: {
          'url': url,
          'title': ?title,
        },
      );
    } else {
      res.toast();
    }
  }
}
