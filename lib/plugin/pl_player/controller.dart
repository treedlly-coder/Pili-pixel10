Warning: truncated output (original token count: 27661)
Total output lines: 3353

import 'package:PiliPlus/plugin/pl_player/pixel_engine.dart';
import 'package:PiliPlus/plugin/pl_player/pixel_gain.dart';
import 'package:PiliPlus/utils/pixel_playback.dart';
import 'package:PiliPlus/utils/connectivity_utils.dart';
import 'package:PiliPlus/utils/pixel_interaction.dart';
import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:PiliPlus/utils/pixel_video.dart';

import 'dart:async' show StreamSubscription, Timer, TimeoutException, unawaited;
import 'dart:io' show Platform;
import 'dart:math' show max, min;
import 'dart:ui' as ui;

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/video/video_shot/data.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/double_tap_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/duration.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_layout.dart';
import 'package:PiliPlus/plugin/pl_player/models/heart_beat_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/speed_lock_hint.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/plugin/pl_player/utils/fullscreen.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/box_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/utils/pixel_guard.dart';
import 'package:flutter/foundation.dart'
    show clampDouble, kDebugMode, visibleForTesting;
import 'package:flutter/services.dart'
    show DeviceOrientation, KeyDownEvent;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:PiliPlus/utils/pixel_volume.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:native_device_orientation/native_device_orientation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:PiliPlus/plugin/pl_player/models/playback_resume.dart';

typedef PlayCallback = Future<void>? Function();
typedef PlayOwner = ({String tag, Type? type});

class PlPlayerController with BlockConfigMixin, AudioNormalizationMixin {
  Player? _videoPlayerController;
  VideoController? _videoController;

  static PlPlayerController? _instance;

  final Rx<PlayerStatus> _playerStatus = Rx(.paused);
  PlayerStatus get playerStatus => _playerStatus.value;
  set playerStatus(PlayerStatus value) => _playerStatus.value = value;

  final Rx<DataStatus> dataStatus = Rx(.none);

  Duration? seekToPos;
  bool hasToasted = false;
  final RxBool isSeeking = false.obs;

  final RxInt position = RxInt(0);
  final RxInt seekPosition = RxInt(0);
  int get progress => isSeeking.value ? seekPosition.value : position.value;

  int get positionInMilliseconds =>
      videoPlayerController?.state.position.inMilliseconds ?? 0;

  final RxInt buffered = RxInt(0);

  final RxInt duration = RxInt(0);

  int durationInMilliseconds = 0;

  void updateDuration(Duration value) {
    duration.value = value.inSeconds;
    durationInMilliseconds = value.inMilliseconds;
  }

  int _playerCount = 0;

  late double lastPlaybackSpeed = 1.0;
  final RxDouble _playbackSpeed = Pref.playSpeedDefault.obs;
  late final RxDouble _longPressSpeed = Pref.longPressSpeedDefault.obs;

  final RxDouble volume = RxDouble(
    PlatformUtils.isDesktop ? Pref.desktopVolume : 1.0,
  );

  /// 系统音量（仅在应用内音量模式下用于追踪当前系统音量）
  final RxDouble systemVolume = RxDouble(1.0);

  /// duck 相关状态
  final _gain = PixelGain();
  static bool _switching = false;
  bool _holdPlayback = false;
  final systemSilent = false.obs;

  final RxBool showControls = false.obs;

  final RxBool showBrightnessStatus = false.obs;

  final RxBool longPressStatus = false.obs;

  /// 长按倍速锁定（仅当次播放生效，不持久化）
  bool speedLocked = false;

  /// 长按倍速锁定提示（六态，驱动播放器顶部 toast）
  final Rx<SpeedLockHint> speedLockHint = SpeedLockHint.none.obs;

  /// 长按中滑动越线后的预备态：松手才提交锁定/解锁
  bool _speedLockArmed = false;
  Timer? _speedLockHintTimer;

  final RxBool controlsLock = false.obs;

  final RxBool isFullScreen = false.obs;
  late final Rx<FullscreenLayout> fullscreenLayout = Pref.fullscreenLayout.obs;
  bool editingFullscreenLayout = false;

  bool get usesFullscreenLayout => isFullScreen.value && !isLive;

  Future<void> saveFullscreenLayout(FullscreenLayout layout) async {
    await Pref.saveFullscreenLayout(layout);
    fullscreenLayout.value = layout;
  }

  void Function(bool isFullScreen)? onFullScreenChanged;
  bool isLive = false;

  bool _isVertical = false;

  final Rx<VideoFitType> videoFit = Rx(.contain);

  bool _autoPlay = false;

  // 记录历史记录
  int? _aid;
  String? _bvid;
  int? cid;
  int? roomId;
  int? _epid;
  int? _seasonId;
  int? _pgcType;
  VideoType _videoType = VideoType.ugc;
  int _heartDuration = 0;
  PlaybackResume? _playbackResume;
  int? width;
  int? height;

  late final tryLook = !Accounts.get(AccountType.video).isLogin && Pref.p1080;

  late DataSource dataSource;

  Timer? _timer;

  Box setting = GStorage.setting;

  // final Durations durations;

  String get bvid => _bvid!;

  bool isCurrentVideoSource({
    required String bvid,
    required int cid,
  }) =>
      dataStatus.value == DataStatus.loaded && _bvid == bvid && this.cid == cid;

  /// 视频播放速度
  double get playbackSpeed => _playbackSpeed.value;

  // 长按倍速
  double get longPressSpeed => _longPressSpeed.value;

  /// [videoPlayerController] instance of Player
  Player? get videoPlayerController => _videoPlayerController;

  /// [videoController] instance of Player
  VideoController? get videoController => _videoController;

  bool isMuted = false;

  /// 镜像
  late final RxBool flipX = false.obs;

  late final RxBool flipY = false.obs;

  final RxBool isBuffering = true.obs;

  /// 全屏方向
  // ignore: unnecessary_getters_setters
  bool get isVertical => _isVertical;

  set isVertical(bool value) {
    _isVertical = value;
  }

  late List<double> speedList = Pref.speedList;
  late bool enableAutoLongPressSpeed = Pref.enableAutoLongPressSpeed;
  late final showControlDuration = Pref.enableLongShowControl
      ? const Duration(seconds: 30)
      : const Duration(seconds: 3);
  // 字幕
  late double subtitleFontScale = Pref.subtitleFontScale;
  late double subtitleFontScaleFS = Pref.subtitleFontScaleFS;
  late int subtitlePaddingH = Pref.subtitlePaddingH;
  int? tmpSubtitlePaddingB;
  late int subtitlePaddingB = Pref.subtitlePaddingB;
  late double subtitleBgOpacity = Pref.subtitleBgOpacity;
  late double subtitleStrokeWidth = Pref.subtitleStrokeWidth;
  late int subtitleFontWeight = Pref.subtitleFontWeight;
  // 副字幕(位置边距与主字幕共用)
  late double subtitleSecondaryFontScale = Pref.subtitleSecondaryFontScale;
  late double subtitleSecondaryFontScaleFS = Pref.subtitleSecondaryFontScaleFS;
  late double subtitleSecondaryBgOpacity = Pref.subtitleSecondaryBgOpacity;
  late double subtitleSecondaryStrokeWidth = Pref.subtitleSecondaryStrokeWidth;
  late int subtitleSecondaryFontWeight = Pref.subtitleSecondaryFontWeight;
  late double subtitleSecondarySpacing = Pref.subtitleSecondarySpacing;

  // settings
  late final showFSActionItem = Pref.showFSActionItem;
  late final enableShrinkVideoSize = Pref.enableShrinkVideoSize;
  late final enablePinchRotate = Pref.enablePinchRotate;
  late final darkVideoPage = Pref.darkVideoPage;
  late final enableSlideVolumeBrightness = Pref.enableSlideVolumeBrightness;
  late final enableSlideFS = Pref.enableSlideFS;
  late final enableScrollVolume = Pref.enableScrollVolume;
  late final enableDragSubtitle = Pref.enableDragSubtitle;
  late final fastForBackwardInSeconds = Pref.fastForBackwardDuration;
  late final fastForBackwardDuration = Duration(
    seconds: fastForBackwardInSeconds,
  );

  late final horizontalSeasonPanel = Pref.horizontalSeasonPanel;
  late final preInitPlayer = Pref.preInitPlayer;
  late final showRelatedVideo = Pref.showRelatedVideo;
  late final showVideoReply = Pref.showVideoReply;
  late final showBangumiReply = Pref.showBangumiReply;
  late final reverseFromFirst = Pref.reverseFromFirst;
  late final horizontalPreview = Pref.horizontalPreview;
  late final showViewPoints = Pref.showViewPoints;
  late final showFsScreenshotBtn = Pref.showFsScreenshotBtn;
  late final showFsLockBtn = Pref.showFsLockBtn;
  late final showFsLockBtnRight = Pref.showFsLockBtnRight;
  late final lockFsRotation = Pref.lockFsRotation;
  late final keyboardControl = Pref.keyboardControl;
  late final uiScale = Pref.uiScale;

  late final bool autoEnterFullScreen = Pref.autoEnterFullScreen;
  late final bool autoExitFullscreen = Pref.autoExitFullscreen;
  late final bool autoPlayEnable = Pref.autoPlayEnable;
  late final bool enableVerticalExpand = Pref.enableVerticalExpand;

  late final bool tempPlayerConf = Pref.tempPlayerConf;

  static const int videoPictureParameterMin = -100;
  static const int videoPictureParameterMax = 100;
  static const int audioDelayMin = -1000;
  static const int audioDelayMax = 1000;
  static const int audioDelayStep = 10;
  static const Duration _videoPictureSaveDelay = Duration(milliseconds: 300);

  late final RxInt videoBrightness =
      (tempPlayerConf ? 0 : Pref.videoBrightness).obs;
  late final RxInt videoContrast =
      (tempPlayerConf ? 0 : Pref.videoContrast).obs;
  late final RxInt videoSaturation =
      (tempPlayerConf ? 0 : Pref.videoSaturation).obs;
  late final RxInt videoGamma = (tempPlayerConf ? 0 : Pref.videoGamma).obs;
  late final RxInt videoHue = (tempPlayerConf ? 0 : Pref.videoHue).obs;
  late final RxInt audioDelayMs = (tempPlayerConf ? 0 : Pref.audioDelayMs).obs;
  Timer? _videoPictureSaveTimer;

  late int? cacheVideoQa = PlatformUtils.isMobile || Platform.isLinux
      ? null
      : Pref.defaultVideoQa;
  late int cacheAudioQa = Pref.defaultAudioQa;
  bool enableHeart = true;
  late final String? hwdec = Pref.enableHA ? Pref.hardwareDecoding : null;

  late final progressType = Pref.btmProgressBehavior;
  late final enableQuickDouble = Pref.enableQuickDouble;
  late final fullScreenGestureReverse = Pref.fullScreenGestureReverse;

  late final isRelative = Pref.useRelativeSlide;
  late final offset = isRelative
      ? Pref.sliderDuration / 100
      : Pref.sliderDuration * 1000;

  num get sliderScale => isRelative ? durationInMilliseconds * offset : offset;

  // 播放顺序相关
  late PlayRepeat playRepeat = Pref.playRepeat;

  TextStyle _buildSubtitleStyle({
    required double fontScale,
    required double fontScaleFS,
    required int fontWeight,
    required double bgOpacity,
  }) => TextStyle(
    height: 1.5,
    fontSize: 16 * (isFullScreen.value ? fontScaleFS : fontScale),
    letterSpacing: 0.1,
    wordSpacing: 0.1,
    color: Colors.white,
    fontWeight: FontWeight.values[fontWeight],
    backgroundColor: bgOpacity == 0
        ? null
        : Colors.black.withValues(alpha: bgOpacity),
  );

  TextStyle get subTitleStyle => _buildSubtitleStyle(
    fontScale: subtitleFontScale,
    fontScaleFS: subtitleFontScaleFS,
    fontWeight: subtitleFontWeight,
    bgOpacity: subtitleBgOpacity,
  );

  TextStyle get subTitleSecondaryStyle => _buildSubtitleStyle(
    fontScale: subtitleSecondaryFontScale,
    fontScaleFS: subtitleSecondaryFontScaleFS,
    fontWeight: subtitleSecondaryFontWeight,
    bgOpacity: subtitleSecondaryBgOpacity,
  );

  late final Rx<SubtitleViewConfiguration> subtitleConfig = getSubConfig.obs;
  String? _activeVideoContextKey;

  SubtitleViewConfiguration get getSubConfig {
    final subTitleStyle = this.subTitleStyle;
    final secondaryStyle = subTitleSecondaryStyle;

    // 无背景时用描边保证可读性,主副字幕各自独立
    TextStyle? strokeOf(TextStyle base, double bgOpacity, double strokeWidth) =>
        bgOpacity == 0
        ? base.copyWith(
            color: null,
            background: null,
            backgroundColor: null,
            foreground: Paint()
              ..color = Colors.black
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeWidth,
          )
        : null;

    return SubtitleViewConfiguration(
      style: subTitleStyle,
      strokeStyle: strokeOf(
        subTitleStyle,
        subtitleBgOpacity,
        subtitleStrokeWidth,
      ),
      secondaryStyle: secondaryStyle,
      secondaryStrokeStyle: strokeOf(
        secondaryStyle,
        subtitleSecondaryBgOpacity,
        subtitleSecondaryStrokeWidth,
      ),
      spacing: subtitleSecondarySpacing,
      padding: EdgeInsets.only(
        left: subtitlePaddingH.toDouble(),
        right: subtitlePaddingH.toDouble(),
        bottom: subtitlePaddingB.toDouble(),
      ),
      textScaleFactor: 1,
    );
  }

  void updateSubtitleStyle() {
    subtitleConfig.value = getSubConfig;
  }

  void onUpdatePadding(EdgeInsets padding) {
    tmpSubtitlePaddingB = null;
    subtitlePaddingB = padding.bottom.round().clamp(0, 200);
    updateSubtitleStyle();
    putSubtitleSettings();
  }

  static PlPlayerController? get instance => _instance;

  static bool instanceExists() {
    return _instance != null;
  }

  static void setPlayCallBack(
    PlayCallback? playCallBack, {
    PlayOwner? playOwner,
  }) {
    _playCallBack = playCallBack;
    if (_playOwner != playOwner) _instance?._cancelRetry();
    _playOwner = playOwner;
    if (playOwner != null) _instance?.visible = true;
  }

  static void releaseOwner(String tag) {
    if (_playOwner?.tag == tag) setPlayCallBack(null);
  }

  static PlayOwner? _playOwner;
  static PlayOwner? get playOwner => _playOwner;
  static PlayCallback? _playCallBack;

  static Future<void>? playIfExists() {
    if (_instance != null && !(_instance!.playerStatus.isPlaying)) {
      return _instance!.play();
    }
    return _playCallBack?.call();
  }

  // try to get PlayerStatus
  static PlayerStatus? getPlayerStatusIfExists() {
    return _instance?.playerStatus;
  }

  static Future<void>? pauseIfExists({
    bool notify = true,
    bool isInterrupt = false,
  }) {
    if (_instance?.playerStatus.isPlaying ?? false) {
      return _instance?.pause(notify: notify, isInterrupt: isInterrupt);
    }
    return null;
  }

  static Future<void>? seekToIfExists(Duration position) {
    return _instance?.seekTo(position);
  }

  static double? getVolumeIfExists() {
    return _instance?.volume.value;
  }

  static Future<void>? setVolumeIfExists(
    double volumeNew, {
    bool showIndicator = true,
  }) {
    return _instance?.setVolume(volumeNew, showIndicator: showIndicator);
  }

  Box video = GStorage.video;

  bool visible = true;

  DeviceOrientation? _orientation;
  late final checkIsAutoRotate = Platform.isAndroid && mode != .gravity;
  StreamSubscription<OrientationParams>? _orientationListener;
  OrientationParams? _pendingLayoutOrientation;

  void finishFullscreenLayoutEditing({required bool applyOrientation}) {
    editingFullscreenLayout = false;
    final pending = _pendingLayoutOrientation;
    _pendingLayoutOrientation = null;
    if (applyOrientation && pending != null) {
      _onOrientationChanged(pending);
    }
  }

  void _stopOrientationListener() {
    _orientationListener?.cancel();
    _orientationListener = null;
  }

  void _onOrientationChanged(OrientationParams param) {
    _orientation = param.orientation;
    if (editingFullscreenLayout) {
      _pendingLayoutOrientation = param;
      return;
    }
    if (!visible || _appHidden || _playOwner == null) return;
    if (controlsLock.value && (lockFsRotation || _isVertical ||
        !this.isFullScreen.value || param.orientation == .portraitUp ||
        param.orientation == .portraitDown)) return;
    final orientation = param.orientation;
    final isFullScreen = this.isFullScreen.value;
    if (checkIsAutoRotate &&
        param.isAutoRotate != true &&
        (!isFullScreen ||
            _isVertical ||
            orientation == .portraitUp ||
            orientation == .portraitDown)) {
      return;
    }
    switch (orientation) {
      case .portraitUp:
        if (!horizontalScreen && !_isVertical && isFullScreen) {
          if (!isManualFS) {
            triggerFullScreen(status: false, orientation: orientation);
          }
        } else {
          portraitUpMode();
        }
      case .portraitDown:
        if (!horizontalScreen) return;
        portraitDownMode();
      case .landscapeLeft:
        if (!horizontalScreen && !isFullScreen) {
          triggerFullScreen(orientation: orientation, isManualFS: false);
        } else {
          landscapeLeftMode();
        }
      case .landscapeRight:
        if (!horizontalScreen && !isFullScreen) {
          triggerFullScreen(orientation: orientation, isManualFS: false);
        } else {
          landscapeRightMode();
        }
    }
  }

  @visibleForTesting
  PlPlayerController.forTesting(Player player, {Future<bool?> Function()? wifiCheck})
    : _videoPlayerController = player {
    _wifiCheck = wifiCheck ?? _wifiCheck;
    _playerCount = 1;
    enableHeart = false;
    _startListeners(player);
  }

  PlPlayerController._() {
    if (PlatformUtils.isMobile && !DeviceUtils.isChromeOS) {
      _orientationListener = NativeDeviceOrientationPlatform.instance
          .onOrientationChanged(
            checkIsAutoRotate: checkIsAutoRotate,
            angleDegrees: Platform.isAndroid ? Pref.angleDegrees : null,
          )
          .listen(_onOrientationChanged);
    }

    if (!Accounts.heartbeat.isLogin || Pref.historyPause) {
      enableHeart = false;
    }

  }
  // 获取实例 传参
  static PlPlayerController getInstance({bool isLive = false}) {
    // 如果实例尚未创建，则创建一个新实例
    if (isLive && PixelRuntime.enabled) PixelEngine.instance.discard();
    return (_instance ??= PlPlayerController._())
      ..isLive = isLive
      .._playerCount += 1;
  }

  static PlPlayerController ensureInstance({bool isLive = false}) {
    final current = _instance;
    if (current == null || current._playerCount <= 0) {
      return getInstance(isLive: isLive);
    }
    return current..isLive = isLive;
  }

  void resetTempSettings({int? nextPgcType}) {
    if (!tempPlayerConf) {
      return;
    }

    if (kDebugMode) {
      debugPrint(
        '[PlPlayer] resetTempSettings (currentContext: $_activeVideoContextKey, nextPgcType: $nextPgcType)',
      );
    }

    playRepeat = Pref.playRepeat;
    cacheVideoQa = PlatformUtils.isMobile ? null : Pref.defaultVideoQa;
    cacheAudioQa = Pref.defaultAudioQa;
    if (_playbackSpeed.value != playSpeedDefault) {
      unawaited(setPlaybackSpeed(playSpeedDefault));
    }

    resetAllVideoPictureParameters(persist: false);
  }

  int _normalizeVideoPictureParameter(num value) => value
      .round()
      .clamp(
        videoPictureParameterMin,
        videoPictureParameterMax,
      )
      .toInt();

  RxInt? _videoPictureParameterState(String property) => switch (property) {
    'brightness' => videoBrightness,
    'contrast' => videoContrast,
    'saturation' => videoSaturation,
    'gamma' => videoGamma,
    'hue' => videoHue,
    _ => null,
  };

  void setVideoPictureParameter(String property, num value) {
    final state = _videoPictureParameterState(property);
    if (state == null) return;

    final normalized = _normalizeVideoPictureParameter(value);
    state.value = normalized;
    _applyVideoPictureProperty(property, normalized);
    _scheduleVideoPictureSettingsSave();
  }

  void resetVideoPictureParameter(String property) {
    setVideoPictureParameter(property, 0);
  }

  void setAudioDelay(int value) {
    audioDelayMs.value = value.clamp(audioDelayMin, audioDelayMax).toInt();
    _applyAudioDelay();
    _scheduleVideoPictureSettingsSave();
  }

  void resetAudioDelay() => setAudioDelay(0);

  void _applyAudioDelay() {
    final player = _videoPlayerController;
    if (player == null) return;
    try {
      player.setProperty('audio-delay', (audioDelayMs.value / 1000).toString());
    } catch (_) {}
  }

  void resetAllVideoPictureParameters({bool persist = true}) {
    videoBrightness.value = 0;
    videoContrast.value = 0;
    videoSaturation.value = 0;
    videoGamma.value = 0;
    videoHue.value = 0;
    audioDelayMs.value = 0;
    applyVideoPictureParameters();
    if (persist) {
      _scheduleVideoPictureSettingsSave();
    }
  }

  void _applyVideoPictureProperty(String property, int value) {
    final player = _videoPlayerController;
    if (player == null) return;
    try {
      player.setProperty(property, value.toString());
    } catch (_) {}
  }

  void applyVideoPictureParameters([Player? target]) {
    final player = target ?? _videoPlayerController;
    if (player == null) return;
    try {
      player
        ..setProperty('brightness', videoBrightness.value.toString())
        ..setProperty('contrast', videoContrast.value.toString())
        ..setProperty('saturation', videoSaturation.value.toString())
        ..setProperty('gamma', videoGamma.value.toString())
        ..setProperty('hue', videoHue.value.toString())
        ..setProperty('audio-delay', (audioDelayMs.value / 1000).toString());
    } catch (_) {}
  }

  void _scheduleVideoPictureSettingsSave() {
    if (tempPlayerConf) return;
    _videoPictureSaveTimer?.cancel();
    _videoPictureSaveTimer = Timer(
      _videoPictureSaveDelay,
      persistVideoPictureSettings,
    );
  }

  void persistVideoPictureSettings() {
    _videoPictureSaveTimer?.cancel();
    _videoPictureSaveTimer = null;
    if (tempPlayerConf) return;
    setting.putAllNE({
      SettingBoxKey.videoBrightness: videoBrightness.value,
      SettingBoxKey.videoContrast: videoContrast.value,
      SettingBoxKey.videoSaturation: videoSaturation.value,
      SettingBoxKey.videoGamma: videoGamma.value,
      SettingBoxKey.videoHue: videoHue.value,
      SettingBoxKey.audioDelayMs: audioDelayMs.value,
    });
  }

  int _sourceSerial = 0;
  int predictionRevision = 0;
  (int, int) get resumeTicket => (_sourceSerial, _playIntent);
  bool canResume((int, int) ticket) =>
      ticket == resumeTicket && visible && !_appHidden &&
      _loadedSerial == _sourceSerial && _playerCount > 0 &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  bool Function()? _sourceValid;
  bool Function()? _needsWifi;
  VoidCallback? _onBlocked, _cancelAdjacent;
  PlayAttempt? _attempt;
  bool _denied = false;
  Future<bool?> Function() _wifiCheck = () => ConnectivityUtils.wifiStatus;
  Future<void> Function(bool Function())? _renewPrepared;
  bool _pendingOpenError = false;

  bool _abandonOpen() {
    _denied = true;
    _attempt?.finish(PlayOutcome.abandoned);
    return false;
  }

  bool _checkOpen(bool verified) {
    if (_sourceValid == null) return true;
    if (_playerCount == 0) return _abandonOpen();
    if (!_sourceValid!() || !visible || _appHidden) {
      return _abandonOpen();
    }
    if (!verified && _needsWifi!()) {
      _denied = true;
      _attempt?.finish(PlayOutcome.blocked);
      _onBlocked?.call();
      return false;
    }
    return true;
  }

  void _forgetGuard() {
    _sourceValid = _needsWifi = null;
    _cancelAdjacent = _onBlocked = null;
    _freshTracks = null;
    _onFreshOpen = null;
    _finishLookup();
    _renewPrepared = null;
    _startupFallback = null;
    _watchStartup = false;
    startupFailed.value = false;
    _pendingOpenError = false;
    _attempt = null;
  }

  int? _openingSerial;
  int? _loadedSerial;
  int? _surfaceSerial;

  // Detach before awaiting the next URL. The same native player can still
  // deliver an EOF, position, or delayed retry for the previous episode.
  void beginEpisodeChange() {
    // Both episode paths have just called pause(). Keep its intent valid
    // so that it can release audio focus while the new URL is pending.
    _sourceSerial++;
    _forgetGuard();
    _processing = false;
    _cancelRetry();
    _sampleTimer?.cancel();
    _previewWarmup?.cancel();
    _endTrace();
    _startWakeLockTimer();
    dataStatus.value = DataStatus.none;
  }
  Timer? _sampleTimer;
  Timer? _previewWarmup;

  void _sampleDecoder(NativePlayer player) {
    if (!PixelRuntime.enabled || !identical(player, _videoPlayerController)) return;
    String? read(String key) {
      try {
        return player.getProperty(key);
      } catch (_) {
        return null;
      }
    }

    final trace = _trace;
    if (trace != null && trace.openStartMs != null && trace.settled) {
      final w = int.tryParse(read('width') ?? '');
      final h = int.tryParse(read('height') ?? '');
      final fps = double.tryParse(read('container-fps') ?? '');
      if (w != null && w > 0) trace.videoWidth = w;
      if (h != null && h > 0) trace.videoHeight = h;
      if (fps != null && fps.isFinite && fps > 0) trace.fps = fps;
      final audio = read('audio-codec-name');
      if (audio != null && RegExp(r'^[\w.-]{1,24}$').hasMatch(audio)) trace.audioCodec = audio;
    }
    final hw = read('hwdec-current');
    if (hw != null && hw.isNotEmpty && hw != 'unavailable') {
      final codec = read('video-format') ?? '—';
      PixelRuntime.decoder = '$codec · ${hw == 'no' ? '软件解码' : hw}';
    }
    PixelRuntime.voDrops = int.tryParse(read('frame-drop-count') ?? '') ??
        PixelRuntime.voDrops;
    PixelRuntime.decoderDrops = int.tryParse(read('decoder-frame-drop-count') ?? '') ??
        PixelRuntime.decoderDrops;
  }

  PixelPlayback? _trace;

  Timer? _cacheWindow;
  int? _sourceBits;

  void _closeCacheWindow() {
    _cacheWindow?.cancel();
    _cacheWindow = null;
    _trace?.closeCache(PixelRuntime.elapsed);
  }

  void _sampleCache(NativePlayer player, PixelPlayback trace, int now) {
    if (!trace.observeCache(now)) return;
    bool? paused;
    try {
      final value = player.getProperty('paused-for-cache');
      if (value == 'yes' || value == 'no') paused = value == 'yes';
    } catch (_) {
      // Mark this window unavailable; a missing sample must not mean zero.
    }
    trace.cacheState(paused, now);
  }

  void _startCacheWindow(NativePlayer player, PixelPlayback trace) {
    final now = PixelRuntime.elapsed;
    if (_cacheWindow != null || !trace.observeCache(now)) return;
    _sampleCache(player, trace, now);
    final end = trace.cacheDeadline!;
    _cacheWindow = Timer(Duration(milliseconds: end - now), () {
      if (identical(trace, _trace)) {
        trace.closeCache(end);
        _cacheWindow = null;
      }
    });
  }

  void _endTrace() {
    if (PixelRuntime.benchmark) PixelRuntime.benchmarkReady.value = false;
    _closeCacheWindow();
    _trace?.finish(PixelRuntime.elapsed);
    _trace = null;
  }

  Future<void> afterVideoStart(VoidCallback task) async {
    final trace = _trace;
    if (trace != null && !trace.settled) {
      await trace.ready.timeout(const Duration(seconds: 5), onTimeout: () {});
      if (!identical(trace, _trace) || _appHidden || _playerCount == 0) return;
    }
    task();
  }

  Future<void> _firstFrame(VideoController output, int serial, PixelPlayback trace) async {
    try {
      await output.waitUntilFirstFrameRendered;
      if (serial != _sourceSerial || !identical(output, _videoController)) return;
      if (!identical(trace, _trace)) return;
      trace.frame(PixelRuntime.elapsed);
      PixelRuntime.record(trace);
      if (_videoPlayerController case final active?) {
        _startCacheWindow(active, trace);
        _sampleDecoder(active);
      }
    } catch (_) {
      // Metrics are optional. Opening the video never waits for the probe.
    }
  }

  bool _processing = false;
  bool get processing => _processing;

  // offline

  // 初始化资源
  Future<void> setDataSource(
    DataSource dataSource, {
    VodRequest? request,
    NetworkSource? startupFallback,
    String? noBackup,
    void Function(NetworkSource)? onFreshOpen,
    Future<NetworkSource?> Function(DataSource, bool Function())? freshTracks,
    PlayAttempt? attempt,
    bool Function()? sourceValid,
    Future<void> Function(bool Function())? renewPrepared,
    bool Function()? needsWifi,
    VoidCallback? onBlocked,
    VoidCallback? cancelAdjacent,
    PlayEntry entry = PlayEntry.other,
    int? tapAt,
    int? priorAddressMs,
    int? videoBitsPerSecond,
    bool isLive = false,
    bool autoplay = true,
    // 初始化播放位置
    Duration? seekTo,
    PlaybackResume? playbackResume,
    // 初始化播放速度
    double speed = 1.0,
    int? width,
    int? height,
    Duration? duration,
    // 方向
    bool? isVertical,
    // 记录历史记录
    int? aid,
    String? bvid,
    int? cid,
    int? roomId,
    int? epid,
    int? seasonId,
    int? pgcType,
    VideoType? videoType,
    VoidCallback? onInit,
    Volume? volume,
    bool autoFullScreenFlag = false,
    int? rotate,
  }) async {
    // Only the user-initiated reload of the already active item is exempt.
    // Keep the original Wi-Fi predicate intact for every subsequent retry.
    final manualReload = entry == PlayEntry.quality && bvid != null && cid != null &&
        isCurrentVideoSource(bvid: bvid, cid: cid) &&
        _sourceValid?.call() == true && sourceValid?.call() == true;
    _cancelAdjacent?.call();
    _cancelRetry();
    _pendingOpenError = false;
    _finishLookup();
    _freshTracks = freshTracks;
    _onFreshOpen = onFreshOpen;
    _renewPrepared = renewPrepared;
    _retryUsed = attempt?.renewed == true;
    if (_attempt != attempt) _attempt?.finish(PlayOutcome.replaced);
    _playIntent++;
    PixelRuntime.startCheck('准备播放器');
    final serial = ++_sourceSerial;
    _sourceValid = sourceValid;
    _needsWifi = needsWifi;
    _onBlocked = onBlocked;
    _cancelAdjacent = cancelAdjacent;
    _denied = false;
    _attempt = attempt;
    try {
      _processing = true;
      _sampleTimer?.cancel();
      _previewWarmup?.cancel();
      _endTrace();
      _pixelFps = 0;
      _playbackResume = playbackResume;
      // 换视频/换P：结束长按及倍速锁定，恢复长按前速度。
      // 必须先于临时配置重置执行，否则 lastPlaybackSpeed 会被先行覆盖
      await releaseSpeedLock();
      if (serial != _sourceSerial) return;
    final nextVideoContextKey = [videoType ?? VideoType.ugc, bvid, cid, epid, seasonId]
        .map((value) => value?.toString() ?? '').join('|');
      final shouldResetTempSettings =
          tempPlayerConf &&
          _activeVideoContextKey != null &&
          nextVideoContextKey != _activeVideoContextKey;
      if (shouldResetTempSettings) {
        resetTempSettings(nextPgcType: pgcType);
      }
      _activeVideoContextKey = nextVideoContextKey;

      this.isLive = isLive;
      _videoType = videoType ?? VideoType.ugc;
      this.width = width;
      this.height = height;
      _routeKey = '';
      var preferred = false;
      if (!isLive && dataSource is NetworkSource && startupFallback != null &&
          playbackResume?.hasUserTarget != true) {
        final main = dataSource;
        final alt = startupFallback;
        if (_routes.preferBackup(_key(main), _key(alt), PixelRuntime.elapsed)) {
          dataSource = alt;
          startupFallback = main;
          preferred = true;
        }
        _routeKey = _key(dataSource);
      }
      this.dataSource = dataSource;
      _startupFallback = startupFallback;
      _motion = StartupMotion(playbackResume?.pendingTarget ?? seekTo ?? Duration.zero);
      _watchStartup = !isLive && playbackResume?.hasUserTarget != true &&
          (dataSource.videoSource.startsWith('https://') ||
           dataSource.videoSource.startsWith('http://'));
      _openReport = PixelRuntime.lastOpen = _watchStartup
          ? OpenReport(entry, _motion.target.inMilliseconds,
              dataSource.audioSource?.isNotEmpty == true, startupFallback != null)
          : null;
      startupFailed.value = false;
      _openReport?.noBackup = noBackup;
      if (preferred) _openReport?.route = '近期优选线路';
      _autoPlay = autoplay;
      // 初始化数据加载状态
      dataStatus.value = DataStatus.loading;
      // 初始化全屏方向
      _isVertical = isVertical ?? false;
      _aid = aid;
      _bvid = bvid;
      this.cid = cid;
      this.roomId = roomId;
      _epid = epid;
      _seasonId = seasonId;
      _pgcType = pgcType;

      if (showSeekPreview) {
        _clearPreview();
      }
      hideDesktopProgressPreview();
      cancelLongPressTimer();
      if (_videoPlayerController != null &&
          _videoPlayerController!.state.playing) {
        await pause(notify: false);
      }

      if (_playerCount == 0) {
        if (kDebugMode) {
          debugPrint(
            '[PlPlayer] setDataSource aborted: _playerCount == 0 before init',
          );
        }
        return;
      }
      // 配置Player 音轨、字幕等等
      if (serial != _sourceSerial) return;
      PixelRuntime.playbackStep = '创建或复用播放器';
      final opened = await _createVideoController(
        dataSource, seekTo, volume, rotate, request, videoBitsPerSecond,
        entry, tapAt, priorAddressMs, manualReload,
      );
      if (serial != _sourceSerial) return;
      if (!opened) {
        _endTrace();
        if (_denied) {
          dataStatus.value = DataStatus.none;
          return;
        }
        attempt?.finish(PlayOutcome.failed);
        dataStatus.value = DataStatus.error;
        return;
      }

      if (_playerCount == 0) {
        if (kDebugMode) {
          debugPrint(
            '[PlPlayer] setDataSource aborted: _playerCount == 0 after createVideoController',
          );
        }
        _removeListeners();
        _videoPlayerController?.dispose();
        _videoPlayerController = null;
        _videoController = null;
        return;
      }

      updateDuration(duration ?? _videoPlayerController!.state.duration);
      position.value = buffered.value = seekTo?.inSeconds ?? 0;

      _loadedSerial = serial;
      dataStatus.value = .loaded;
      if (_canUseSeekPreview) {
        void schedulePreview() {
          _previewWarmup = Timer(const Duration(milliseconds: 850), () {
            if (_sourceSerial == serial && _playerCount > 0 && !_appHidden) {
              unawaited(ensureVideoShot());
            }
          });
        }
        unawaited(afterVideoStart(schedulePreview));
      }

      if (autoFullScreenFlag && autoEnterFullScreen)…9661 tokens truncated…e();
      return;
    }
    playerStatus = PlayerStatus.playing;
  }

  // Already initialized media has no new first-frame event. Track the
  // confirmed start separately, without inventing a frame or restart sample.
  Future<void> playInitialized(PlayAttempt row) async {
    final serial = _sourceSerial;
    final owner = _playOwner;
    if (owner == null || _loadedSerial != serial || _appHidden || !visible ||
        _sourceValid?.call() == false) {
      row.finish(PlayOutcome.abandoned);
      return;
    }
    _attempt = row;
    try {
      await play();
      if (_sourceSerial != serial || owner != _playOwner || _appHidden || !visible) {
        row.finish(PlayOutcome.abandoned);
      } else if (_videoPlayerController?.state.playing == true) {
        row.finish(PlayOutcome.ready, PixelRuntime.elapsed);
      }
    } catch (_) {
      row.finish(PlayOutcome.failed);
      rethrow;
    }
  }

  /// 播放视频
  Future<void> play({
    bool repeat = false,
    bool hideControls = true,
    bool userInitiated = false,
  }) async {
    if (_playerCount == 0) return;
    // 播放时自动隐藏控制条
    final showControlsOnNextPlay = _consumeShowControlsOnNextPlay();
    if (showControlsOnNextPlay) {
      controls = true;
    } else if (hideControls) {
      controls = false;
    }
    // repeat为true，将从头播放
    if (repeat) {
      await seekTo(Duration.zero, userInitiated: userInitiated);
    }

    await _rawPlay();
  }

  /// 暂停播放
  Future<void> pause({bool notify = true, bool isInterrupt = false}) async {
    _cancelAdjacent?.call();
    if (_attempt?.initialized == true) _attempt?.finish(PlayOutcome.abandoned);
    _cancelRetry();
    interruptStartupLookup();
    _closeCacheWindow();
    final intent = ++_playIntent;
    await _videoPlayerController?.pause();
    if (intent != _playIntent) return;
    playerStatus = .paused;

    // 主动暂停时让出音频焦点
    if (!isInterrupt) {
      audioSessionHandler?.setActive(false);
    }
  }

  bool tripling = false;

  /// 隐藏控制条
  void hideTaskControls() {
    _timer?.cancel();
    _timer = Timer(showControlDuration, () {
      if (!isSeeking.value && !tripling && !showDesktopProgressFeedback.value) {
        controls = false;
      }
      _timer = null;
    });
  }

  final _seekTicks = PixelSeekTicks();
  final _seekClock = Stopwatch();

  void updateSeekPosition(int seconds) {
    seekPosition.value = seconds;
    if (PixelRuntime.enabled && _seekTicks.move(seconds, _seekClock.elapsedMilliseconds)) {
      pixelTouch(PixelTouch.soft);
    }
  }

  void onSeekStart(int seekFrom) {
    if (PixelRuntime.enabled) {
      _seekClock
        ..reset()
        ..start();
      _seekTicks.start(seekFrom, 0);
    }
    seekPosition.value = seekFrom;
    isSeeking.value = true;
  }

  void onSeekEnd() {
    _seekClock.stop();
    _seekTicks.stop();
    hidePreviewIfNeeded();
    hasToasted = false;
    isSeeking.value = false;
    if (PlatformUtils.isDesktop) {
      requireDesktopProgressHoverReenter = _desktopProgressPointerInside;
      hideDesktopProgressPreview();
    }
    hideTaskControls();
  }

  final RxBool volumeIndicator = false.obs;
  Timer? volumeTimer;
  int _volumeMode = 0;

  double get maxVolume => PlatformUtils.isDesktop
      ? Pref.maxVolume
      : (Pref.enableAppVolume && Pref.enableVolumeBoost ? 2.0 : 1.0);

  // 音量增强二次确认：是否已解锁突破 100%（松手后重置）
  bool volumeBoostUnlocked = false;

  // 手势滑动时的音量上限：未解锁时最大 1.0，解锁后最大 2.0
  double get gestureVolumeMax {
    if (Pref.enableAppVolume && Pref.enableVolumeBoost) {
      return volumeBoostUnlocked ? 2.0 : 1.0;
    }
    return maxVolume;
  }

  void startVolumeTouch() {
    if (PlatformUtils.isMobile && !Pref.enableAppVolume) PixelVolume.shared.beginTouch();
  }

  void finishVolumeTouch() {
    if (PlatformUtils.isMobile) PixelVolume.shared.endTouch();
  }

  // 松手时重置解锁状态
  void onVolumeGestureEnd() {
    finishVolumeTouch();
    if (Pref.enableAppVolume && Pref.enableVolumeBoost) {
      volumeBoostUnlocked = false;
    }
  }

  Future<void> setVolume(double volume, {bool showIndicator = true}) async {
    if (_switching || !volume.isFinite) return;
    final independent = Pref.enableAppVolume;
    final mode = _volumeMode;
    if (PlatformUtils.isMobile && independent) {
      volume = PixelGain.bounded(volume, Pref.enableVolumeBoost);
    }
    if (this.volume.value != volume) {
      if (PlatformUtils.isMobile && !independent &&
          !PixelVolume.shared.request(volume)) return;
      this.volume.value = volume;
      try {
        if (PlatformUtils.isDesktop) {
          await setVolumeCapped(_videoPlayerController, volume);
        } else if (independent) {
          _gain.select(volume, Pref.enableVolumeBoost);
          await setVolumeCapped(_videoPlayerController, isMuted ? 0 : _gain.output);
        }
      } catch (err) {
        if (kDebugMode) debugPrint(err.toString());
      }
    }
    if (mode != _volumeMode || _switching) return;
    if (showIndicator) {
      volumeIndicator.value = true;
    }
    volumeTimer?.cancel();
    volumeTimer = Timer(const Duration(milliseconds: 200), () {
      volumeIndicator.value = false;
      if (PlatformUtils.isDesktop) {
        setting.put(SettingBoxKey.desktopVolume, volume.toPrecision(3));
      } else if (independent && Pref.enableAppVolume && mode == _volumeMode) {
        Pref.appVolume = _gain.target;
      }
    });
  }

  /// Commit only after validation. No optimistic preference is visible to a
  /// concurrent player initialization, interrupted write or second switch.
  static Future<bool> changeVolumeMode(bool independent) async {
    if (_switching) return false;
    if (independent == Pref.enableAppVolume) return true;
    final c = instance;
    final player = c?._videoPlayerController;
    if (c?._gain.ducked == true || c?.isMuted == true || c?._creating != null) {
      SmartDialog.showToast('请在临时降音、静音或加载结束后再切换');
      return false;
    }
    final serial = c?._volumeMode;
    final source = c?._sourceSerial;
    final stored = Pref.appVolume;
    final old = Pref.enableAppVolume;
    final fixedGain = Pref.playerVolume / 100;
    final prior = old
        ? (player == null ? PixelGain.bounded(Pref.appVolume, Pref.enableVolumeBoost)
            : c!._gain.target)
        : fixedGain;
    final next = independent
        ? PixelGain.bounded(fixedGain, Pref.enableVolumeBoost)
        : fixedGain;
    bool valid() => identical(c, instance) && c?._volumeMode == serial &&
        c?._sourceSerial == source && (next <= prior || player?.state.playing != true) &&
        identical(player, c?._videoPlayerController) && c?._creating == null &&
        c?._gain.ducked != true && c?.isMuted != true &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    c?.volumeTimer?.cancel();
    _switching = true;
    c?.volumeIndicator.value = false;
    PixelVolume.shared.cancelDrag();
    var applied = false;
    try {
      // Keep playback paused across any upward handoff. No automatic resume.
      if (old && player != null) await GStorage.setting.put(SettingBoxKey.appVolume, prior);
      if (player != null && next > prior) {
        c!._holdPlayback = true;
        await c.pause();
        if (!valid() || player.state.playing) return false;
      }
      final checked = await PixelGain.prepare(previous: prior, gain: next,
          live: player != null, valid: valid, read: PixelVolume.read, write: PixelVolume.write);
      if (checked == null || !valid() || old != Pref.enableAppVolume) {
        SmartDialog.showToast(next > prior && player == null
            ? '请先将系统媒体音量调至 0，再切换'
            : '音量或设备状态未确认，已保留原模式');
        return false;
      }
      if (player != null) {
        applied = true;
        await c!.setVolumeCapped(player, next);
        if (!valid()) return false;
        if (next > prior) {
          final after = await PixelVolume.read();
          if (!valid() || !checked.matches(after)) return false;
        }
      }
      final committed = await PixelGain.commit(
        valid: valid,
        persist: () => GStorage.setting.putAll({
          SettingBoxKey.enableAppVolume: independent,
          if (independent) SettingBoxKey.appVolume: next,
        }),
        restore: () => GStorage.setting.putAll({
          SettingBoxKey.enableAppVolume: old,
          SettingBoxKey.appVolume: old ? prior : stored,
        }),
        verify: () async => Pref.enableAppVolume == independent &&
            (next <= prior || checked.matches(await PixelVolume.read())),
      );
      if (!committed) {
        SmartDialog.showToast('切换时音频状态变化，已保留原模式');
        return false;
      }
      applied = false;
      if (c != null && identical(c, instance)) {
        c._volumeMode++;
        c._gain.select(independent ? next : 0, Pref.enableVolumeBoost);
        c.volumeBoostUnlocked = false;
        c.systemVolume.value = checked.value;
        c.systemSilent.value = checked.silent;
        c.volume.value = independent ? next : checked.value;
      }
      PixelVolume.shared.reconcile(checked);
      SmartDialog.showToast(independent ? '已切换到应用内音量模式' : '已切换到同步系统音量模式');
      return true;
    } catch (error) {
      SmartDialog.showToast('音量切换失败，请检查音频设备');
      return false;
    } finally {
      try {
        if (applied && c != null && player != null &&
            identical(c._videoPlayerController, player) && !player.disposed) {
          // Never restore a higher gain after an interrupted switch.
          await c.setVolumeCapped(player, c.isMuted ? 0 :
              min(next, old ? c._gain.output : prior));
        }
      } catch (_) {
        if (identical(c, instance)) await c?.pause();
      } finally {
        c?._holdPlayback = false;
        _switching = false;
        unawaited(PixelVolume.shared.refresh());
      }
    }
  }

  Future<void> handleDuck(bool begin) async {
    if (!PlatformUtils.isMobile || _gain.ducked == begin) return;
    _gain.ducked = begin;
    if (_switching) {
      _volumeMode++;
      if (_holdPlayback) return;
    }
    if (Pref.enableAppVolume) {
      await setVolumeCapped(_videoPlayerController, isMuted ? 0 : _gain.output);
    }
  }

  Future<void> togglePlayerMute() async {
    if (_switching) return;
    isMuted = !isMuted;
    final output = PlatformUtils.isDesktop ? volume.value :
        Pref.enableAppVolume ? _gain.output : Pref.playerVolume / 100;
    await setVolumeCapped(_videoPlayerController, isMuted ? 0 : output);
    SmartDialog.showToast(isMuted ? '静音' : '取消静音');
  }

  static Future<bool> changeBoost(bool enabled) async {
    if (_switching || !Pref.enableAppVolume) return false;
    _switching = true;
    try {
      await GStorage.setting.put(SettingBoxKey.enableVolumeBoost, enabled);
      if (!enabled && Pref.appVolume > 1) Pref.appVolume = 1;
      instance?._boostChanged(enabled);
      return true;
    } finally {
      _switching = false;
    }
  }

  void _boostChanged(bool enabled) {
    if (enabled || !Pref.enableAppVolume) return;
    _gain.select(volume.value, false);
    volume.value = _gain.target;
    Pref.appVolume = _gain.target;
    volumeBoostUnlocked = false;
    unawaited(setVolumeCapped(_videoPlayerController, isMuted ? 0 : _gain.output));
  }

  /// Toggle Change the videofit accordingly
  void toggleVideoFit(VideoFitType value) {
    _prefFit = videoFit.value = value;
    video.put(VideoBoxKey.cacheVideoFit, value.index);
  }

  /// 读取fit
  var _prefFit = VideoFitType.values[Pref.cacheVideoFit];
  void _initVideoFit() {
    if (_prefFit == .fill && _isVertical) {
      videoFit.value = .contain;
    } else {
      videoFit.value = _prefFit;
    }
  }

  set controls(bool visible) {
    if (!visible && PlatformUtils.isDesktop) {
      hideDesktopProgressPreview();
    }
    showControls.value = visible;
    _timer?.cancel();
    if (visible) {
      hideTaskControls();
    }
  }

  Timer? longPressTimer;
  void cancelLongPressTimer() {
    longPressTimer?.cancel();
    longPressTimer = null;
  }

  /// 设置长按倍速状态 live模式下禁用
  Future<void> setLongPressStatus(bool val, {bool isCancel = false}) async {
    if (isLive) {
      return;
    }
    if (controlsLock.value) {
      return;
    }
    if (longPressStatus.value == val) {
      return;
    }
    if (val) {
      if (playerStatus.isPlaying) {
        _speedLockArmed = false;
        _cancelSpeedLockHintTimer();
        longPressStatus.value = val;
        pixelTouch(PixelTouch.hold);
        if (speedLocked) {
          // 锁定态：速度已固化为锁定值，不得再调速——setPlaybackSpeed 会
          // 覆盖 lastPlaybackSpeed（锁定前速度），动态倍速下还会二次翻倍
          speedLockHint.value = SpeedLockHint.swipeDownToUnlock;
        } else {
          await setPlaybackSpeed(
            enableAutoLongPressSpeed ? playbackSpeed * 2 : longPressSpeed,
          );
          if (longPressStatus.value) {
            speedLockHint.value = Pref.enableLongPressSpeedLock
                ? SpeedLockHint.swipeUpToLock
                : SpeedLockHint.none;
          }
        }
      }
    } else {
      // 预备态在松手时提交；系统打断（cancel）一律不提交
      final bool commit =
          _speedLockArmed &&
          !isCancel &&
          (speedLocked || Pref.enableLongPressSpeedLock);
      _speedLockArmed = false;
      longPressStatus.value = val;
      if (speedLocked) {
        if (commit) {
          speedLocked = false;
          pixelTouch(PixelTouch.confirm);
          await setPlaybackSpeed(lastPlaybackSpeed);
          _showTransientSpeedLockHint(SpeedLockHint.unlockedConfirm);
        } else {
          speedLockHint.value = SpeedLockHint.none;
        }
      } else {
        if (commit) {
          speedLocked = true;
          pixelTouch(PixelTouch.confirm);
          _showTransientSpeedLockHint(SpeedLockHint.lockedConfirm);
        } else {
          speedLockHint.value = SpeedLockHint.none;
          await setPlaybackSpeed(lastPlaybackSpeed);
        }
      }
    }
  }

  // 长按倍速锁定：预备阈值 = 播放器实高 × 比例，clamp 到人体工学区间。
  // 比例由实测锚点反推（横屏半屏 48/231≈0.21、横屏全屏 96/411≈0.23），
  // 下限保小播放器手感，上限≈2.7cm 为拇指第一指节舒适推程封顶
  static const double _speedLockThresholdRatio = 0.22;
  static const double _speedLockThresholdMin = 48;
  static const double _speedLockThresholdMax = 112;
  static const double _speedLockHysteresis = 10;

  /// 长按中手指移动，dy 为相对长按起点的纵向偏移（上滑为负），
  /// [playerHeight] 为播放器组件实高（决定阈值）。
  /// 越线进入预备态、滑回取消预备，均可反复，提交只发生在松手
  void onLongPressMove(double dy, double playerHeight) {
    if (!longPressStatus.value ||
        (!speedLocked && !Pref.enableLongPressSpeedLock)) {
      return;
    }
    final double threshold = clampDouble(
      playerHeight * _speedLockThresholdRatio,
      _speedLockThresholdMin,
      _speedLockThresholdMax,
    );
    if (speedLocked) {
      // 下滑预备退出
      if (!_speedLockArmed && dy >= threshold) {
        _speedLockArmed = true;
        pixelTouch(PixelTouch.arm);
        speedLockHint.value = SpeedLockHint.releaseToUnlock;
      } else if (_speedLockArmed && dy <= threshold - _speedLockHysteresis) {
        _speedLockArmed = false;
        pixelTouch(PixelTouch.disarm);
        speedLockHint.value = SpeedLockHint.swipeDownToUnlock;
      }
    } else {
      // 上滑预备锁定
      if (!_speedLockArmed && dy <= -threshold) {
        _speedLockArmed = true;
        pixelTouch(PixelTouch.arm);
        speedLockHint.value = SpeedLockHint.releaseToLock;
      } else if (_speedLockArmed && dy >= -(threshold - _speedLockHysteresis)) {
        _speedLockArmed = false;
        pixelTouch(PixelTouch.disarm);
        speedLockHint.value = SpeedLockHint.swipeUpToLock;
      }
    }
  }

  /// 手动调速（倍速菜单/快捷键）：锁定态下先解除锁定再应用所选速度
  Future<void> setManualPlaybackSpeed(double speed) async {
    if (speed != playbackSpeed) pixelTouch(PixelTouch.tick);
    if (speedLocked) {
      await releaseSpeedLock(restoreSpeed: false);
    }
    await setPlaybackSpeed(speed);
  }

  /// 结束长按及倍速锁定；[restoreSpeed] 为 true 时恢复长按前速度
  Future<void> releaseSpeedLock({bool restoreSpeed = true}) async {
    if (!speedLocked && !longPressStatus.value) {
      return;
    }
    longPressStatus.value = false;
    speedLocked = false;
    _speedLockArmed = false;
    _cancelSpeedLockHintTimer();
    speedLockHint.value = SpeedLockHint.none;
    if (restoreSpeed) {
      await setPlaybackSpeed(lastPlaybackSpeed);
    }
  }

  void _showTransientSpeedLockHint(SpeedLockHint hint) {
    speedLockHint.value = hint;
    _speedLockHintTimer?.cancel();
    _speedLockHintTimer = Timer(const Duration(seconds: 2), () {
      if (speedLockHint.value == hint) {
        speedLockHint.value = SpeedLockHint.none;
      }
    });
  }

  void _cancelSpeedLockHintTimer() {
    _speedLockHintTimer?.cancel();
    _speedLockHintTimer = null;
  }

  bool get isCompleted =>
      videoPlayerController!.state.completed ||
      durationInMilliseconds - positionInMilliseconds <= 50;

  // 双击播放、暂停
  Future<void> onDoubleTapCenter() async {
    if (videoPlayerController == null) return;
    pixelTouch(PixelTouch.transport);
    if (!isLive && isCompleted) {
      await seekTo(Duration.zero);
      await _rawPlay();
    } else if (videoPlayerController!.state.playing) {
      await pause();
    } else {
      await _rawPlay();
    }
  }

  final RxBool mountSeekBackwardButton = false.obs;
  final RxBool mountSeekForwardButton = false.obs;

  void onDoubleTapSeekBackward() {
    mountSeekBackwardButton.value = true;
  }

  void onDoubleTapSeekForward() {
    mountSeekForwardButton.value = true;
  }

  void onForward(Duration duration) {
    onForwardBackward(videoPlayerController!.state.position + duration);
  }

  void onBackward(Duration duration) {
    onForwardBackward(videoPlayerController!.state.position - duration);
  }

  void multiBackwardStart([_]) {
    isSeeking.value = true;
    seekPosition.value = max(0, seekPosition.value - fastForBackwardInSeconds);
  }

  void multiBackwardEnd() {
    if (isSeeking.value) {
      isSeeking.value = false;
      onForwardBackward(Duration(seconds: seekPosition.value));
    } else {
      onBackward(fastForBackwardDuration);
    }
  }

  void onForwardBackward(Duration duration) {
    pixelTouch(PixelTouch.tick);
    seekTo(
      duration.clamp(Duration.zero, videoPlayerController!.state.duration),
    ).whenComplete(play);
  }

  void doubleTapFuc(DoubleTapType type) {
    if (!enableQuickDouble) {
      onDoubleTapCenter();
      return;
    }
    switch (type) {
      case DoubleTapType.left:
        // 双击左边区域 👈
        onDoubleTapSeekBackward();
        break;
      case DoubleTapType.center:
        onDoubleTapCenter();
        break;
      case DoubleTapType.right:
        // 双击右边区域 👈
        onDoubleTapSeekForward();
        break;
    }
  }

  /// 关闭控制栏
  void onLockControl(bool val) {
    feedBack();
    controlsLock.value = val;
    if (val) {
      hideDesktopProgressPreview();
    }
    if (!val && showControls.value) {
      showControls.refresh();
    }
    controls = !val;
  }

  void _setFullScreen(bool val) {
    isFullScreen.value = val;
    updateSubtitleStyle();
    onFullScreenChanged?.call(val);
  }

  double screenRatio = 0.0;
  bool isManualFS = true;
  late final FullScreenMode mode = Pref.fullScreenMode;
  late final horizontalScreen = Pref.horizontalScreen;
  late final removeSafeArea = Pref.removeSafeArea;

  Future<void>? changeOrientation({
    required bool isVertical,
    DeviceOrientation? orientation,
  }) {
    if (orientation == null && (mode == .none || mode == .gravity)) {
      return null;
    }
    if (orientation == null &&
        (mode == .vertical ||
            (mode == .auto && isVertical) ||
            (mode == .ratio && (isVertical || screenRatio < kScreenRatio)))) {
      return portraitUpMode();
    } else {
      // https://github.com/flutter/flutter/issues/73651
      // https://github.com/flutter/flutter/issues/183708
      if (Platform.isAndroid) {
        if ((orientation ?? _orientation) == .landscapeRight) {
          return landscapeRightMode();
        } else {
          return landscapeLeftMode();
        }
      } else {
        if (orientation == .landscapeLeft) {
          return landscapeLeftMode();
        } else {
          return landscapeRightMode();
        }
      }
    }
  }

  // 全屏
  bool _fsProcessing = false;
  bool _exitPending = false;

  void exitToCover() {
    if (controlsLock.value) onLockControl(false);
    if (_fsProcessing) {
      _exitPending = true;
    } else if (isFullScreen.value) {
      unawaited(triggerFullScreen(status: false));
    }
  }
  Future<void> triggerFullScreen({
    bool status = true,
    bool inAppFullScreen = false,
    DeviceOrientation? orientation,
    bool isManualFS = true,
  }) async {
    if (isFullScreen.value == status) return;

    if (_fsProcessing) return;
    _fsProcessing = true;
    this.isManualFS = isManualFS;
    try {
      if (status) {
        if (PlatformUtils.isMobile) {
          hideSystemBar();
          await changeOrientation(
            isVertical: isVertical,
            orientation: orientation,
          );
        }
      } else {
        if (PlatformUtils.isMobile) {
          if (!removeSafeArea) {
            showSystemBar();
          }
          if (orientation == null && mode == .none) {
            return;
          }
          await resetScreenRotation();
        }
      }
    } finally {
      final exit = _exitPending && status;
      _exitPending = false;
      _setFullScreen(status);
      _fsProcessing = false;
      if (exit) await triggerFullScreen(status: false);
    }
  }

  void addPositionListener(ValueChanged<Duration> listener) {
    if (_playerCount == 0) return;
    _positionListeners.add(listener);
  }

  void removePositionListener(ValueChanged<Duration> listener) =>
      _positionListeners.remove(listener);

  void addStatusLister(ValueChanged<PlayerStatus> listener) {
    if (_playerCount == 0) return;
    _statusListeners.add(listener);
  }

  void removeStatusLister(ValueChanged<PlayerStatus> listener) =>
      _statusListeners.remove(listener);

  // 记录播放记录
  Future<void>? makeHeartBeat(
    int progress, {
    HeartBeatType type = .playing,
    bool isManual = false,
    PlaybackResume? playbackResume,
    dynamic aid,
    dynamic bvid,
    dynamic cid,
    dynamic epid,
    dynamic seasonId,
    dynamic pgcType,
    VideoType? videoType,
  }) {
    // 旧页面退出时播放器可能已换源，指定视频的上报只读取该页的状态。
    final resume = bvid != null || cid != null
        ? playbackResume
        : _playbackResume;
    if (resume?.pendingTarget != null) {
      return null;
    }
    if (!isManual && dataStatus.value != DataStatus.loaded) {
      return null;
    }
    if (isLive ||
        !enableHeart ||
        progress == 0 ||
        (playerStatus.isPaused && !isManual)) {
      return null;
    }

    Future<void> send() {
      return VideoHttp.heartBeat(
        aid: aid ?? _aid,
        bvid: bvid ?? _bvid,
        cid: cid ?? this.cid,
        progress: progress,
        epid: epid ?? _epid,
        seasonId: seasonId ?? _seasonId,
        subType: pgcType ?? _pgcType,
        videoType: videoType ?? _videoType,
      );
    }

    switch (type) {
      case .playing:
        if (progress - _heartDuration >= 5) {
          _heartDuration = progress;
          return send();
        }
      case .status:
        if (progress - _heartDuration >= 2) {
          _heartDuration = progress;
          return send();
        }
      case .completed:
        if (playerStatus.isCompleted &&
            (durationInMilliseconds - positionInMilliseconds) <= 1000) {
          progress = -1;
        }
        return send();
    }
    return null;
  }

  void setPlayRepeat(PlayRepeat type) {
    if (type != playRepeat) _cancelAdjacent?.call();
    playRepeat = type;
    if (!tempPlayerConf) video.put(VideoBoxKey.playRepeat, type.index);
  }

  void putSubtitleSettings() {
    setting.putAllNE({
      SettingBoxKey.subtitleFontScale: subtitleFontScale,
      SettingBoxKey.subtitleFontScaleFS: subtitleFontScaleFS,
      SettingBoxKey.subtitlePaddingH: subtitlePaddingH,
      SettingBoxKey.subtitlePaddingB: subtitlePaddingB,
      SettingBoxKey.subtitleBgOpacity: subtitleBgOpacity,
      SettingBoxKey.subtitleStrokeWidth: subtitleStrokeWidth,
      SettingBoxKey.subtitleFontWeight: subtitleFontWeight,
      SettingBoxKey.subtitleSecondaryFontScale: subtitleSecondaryFontScale,
      SettingBoxKey.subtitleSecondaryFontScaleFS: subtitleSecondaryFontScaleFS,
      SettingBoxKey.subtitleSecondaryBgOpacity: subtitleSecondaryBgOpacity,
      SettingBoxKey.subtitleSecondaryStrokeWidth: subtitleSecondaryStrokeWidth,
      SettingBoxKey.subtitleSecondaryFontWeight: subtitleSecondaryFontWeight,
      SettingBoxKey.subtitleSecondarySpacing: subtitleSecondarySpacing,
    });
  }

  bool _isCloseAll = false;
  bool get isCloseAll => _isCloseAll;

  Future<void>? resetScreenRotation() {
    if (horizontalScreen) {
      return fullMode();
    } else {
      return portraitUpMode();
    }
  }

  void onCloseAll() {
    _isCloseAll = true;
    dispose();
    Get.until((route) => route.isFirst);
  }

  void dispose() {
    // 每次减1，最后销毁
    resetScreenRotation();
    cancelLongPressTimer();
    _cancelSpeedLockHintTimer();
    speedLocked = false;
    _speedLockArmed = false;
    speedLockHint.value = SpeedLockHint.none;
    if (!_isCloseAll && _playerCount > 1) {
      _playerCount -= 1;
      _heartDuration = 0;
      return;
    }

    if (!identical(_instance, this) && _playerCount == 0) return;
    _playerCount = 0;
    _volumeMode++;
    volumeTimer?.cancel();
    _cancelRetry();
    _playIntent++;
    audioSessionHandler?.setActive(false);
    onFullScreenChanged = null;
    _sourceSerial++;
    _forgetGuard();
    _endTrace();
    _sampleTimer?.cancel();
    _previewWarmup?.cancel();
    if (_videoPlayerController case final player?) _sampleDecoder(player);
    PixelRuntime.cadence();
    if (removeSafeArea) {
      showSystemBar();
    }
    _stopOrientationListener();
    setPlayCallBack(null);
    hideDesktopProgressPreview();
    if (showSeekPreview) {
      _clearPreview();
    }
    _timer?.cancel();
    persistVideoPictureSettings();
    _removeListeners();
    _positionListeners.clear();
    _statusListeners.clear();
    _stopWakeLockTimer();
    WakelockPlus.disable();
    if (kDebugMode) {
      debugPrint('dispose player');
    }
    _videoPlayerController?.dispose();
    _videoPlayerController = null;
    _videoController = null;
    _activeVideoContextKey = null;
    _instance = null;
    videoPlayerServiceHandler?.clear();
  }

  static void updatePlayCount() {
    final current = _instance;
    if (current == null) return;
    if (current._playerCount <= 1) {
      current.dispose();
    } else {
      current._playerCount--;
    }
  }

  late final Map<String, ui.Image?> previewCache = {};
  LoadingState<VideoShotData>? videoShot;
  late final RxBool showPreview = false.obs;
  late final showSeekPreview = Pref.showSeekPreview;
  late final previewIndex = RxnInt();
  final RxBool showDesktopProgressFeedback = false.obs;
  final Rx<double?> desktopProgressHoverValue = Rx<double?>(null);
  final Rx<double?> desktopProgressPreviewValue = Rx<double?>(null);
  final RxInt progressPreviewSeconds = 0.obs;
  final RxInt desktopProgressPreviewLayoutVersion = 0.obs;
  bool _desktopProgressPointerInside = false;
  bool requireDesktopProgressHoverReenter = false;

  bool get _canUseSeekPreview => showSeekPreview && cid != null;

  void refreshDesktopProgressPreviewLayout() {
    desktopProgressPreviewLayoutVersion.value++;
  }

  double _progressValueFromDuration(Duration value) {
    if (durationInMilliseconds <= 0) {
      return 0.0;
    }
    return (value.inMilliseconds / durationInMilliseconds).clamp(0.0, 1.0);
  }

  void _setDesktopProgressPreviewState(Duration value) {
    final progressValue = _progressValueFromDuration(value);
    progressPreviewSeconds.value = value.inSeconds;
    desktopProgressHoverValue.value = progressValue;
    desktopProgressPreviewValue.value = progressValue;
  }

  void updateDesktopProgressPreviewFromDrag(Duration value) {
    if (!PlatformUtils.isDesktop) {
      return;
    }
    _setDesktopProgressPreviewState(value);
    showDesktopProgressFeedback.value = true;
    if (showSeekPreview) {
      updatePreviewIndex(value.inSeconds);
    }
  }

  void onDesktopProgressDragStart(Duration value) {
    _desktopProgressPointerInside = true;
    requireDesktopProgressHoverReenter = false;
    updateDesktopProgressPreviewFromDrag(value);
  }

  void onDesktopProgressHoverStart(Duration value) {
    _desktopProgressPointerInside = true;
    if (controlsLock.value || isSeeking.value) {
      return;
    }
    if (requireDesktopProgressHoverReenter) {
      return;
    }
    _setDesktopProgressPreviewState(value);
    showDesktopProgressFeedback.value = true;
    if (showSeekPreview) {
      updatePreviewIndex(value.inSeconds);
    }
  }

  void onDesktopProgressHoverUpdate(Duration value) {
    _desktopProgressPointerInside = true;
    if (controlsLock.value || isSeeking.value) {
      return;
    }
    if (requireDesktopProgressHoverReenter) {
      return;
    }
    _setDesktopProgressPreviewState(value);
    showDesktopProgressFeedback.value = true;
    if (showSeekPreview) {
      updatePreviewIndex(value.inSeconds);
    }
  }

  void onDesktopProgressHoverEnd() {
    _desktopProgressPointerInside = false;
    requireDesktopProgressHoverReenter = false;
    if (!isSeeking.value) {
      hideDesktopProgressPreview();
      hideTaskControls();
    }
  }

  void hideDesktopProgressPreview() {
    showDesktopProgressFeedback.value = false;
    desktopProgressHoverValue.value = null;
    desktopProgressPreviewValue.value = null;
    if (showSeekPreview) {
      showPreview.value = false;
    }
  }

  void _setPreviewIndexFromShot(int seconds) {
    final shot = videoShot;
    if (shot case Success(:final response)) {
      previewIndex.value = max(
        0,
        (response.index.where((item) => item <= seconds).length - 2),
      );
    }
  }

  Future<void> ensureVideoShot() async {
    if (!_canUseSeekPreview) {
      return;
    }
    if (videoShot is Loading) {
      return;
    }
    if (videoShot case Success()) {
      return;
    }

    final requestBvid = bvid;
    final requestCid = cid!;
    videoShot = LoadingState.loading();
    final response = await VideoHttp.videoshot(
      bvid: requestBvid,
      cid: requestCid,
    );
    if (requestBvid != _bvid || requestCid != cid) {
      return;
    }

    videoShot = response;
    if (!showPreview.value) {
      return;
    }
    if (response case Success()) {
      _setPreviewIndexFromShot(progressPreviewSeconds.value);
    } else {
      showPreview.value = false;
      previewIndex.value = null;
    }
  }

  void updatePreviewIndex(int seconds) {
    if (!_canUseSeekPreview) {
      return;
    }
    showPreview.value = true;
    if (videoShot == null) {
      previewIndex.value = null;
      unawaited(ensureVideoShot());
      return;
    }
    if (videoShot is Loading) {
      previewIndex.value = null;
      return;
    }
    if (videoShot case Success()) {
      _setPreviewIndexFromShot(seconds);
    } else {
      showPreview.value = false;
      previewIndex.value = null;
    }
  }

  void hidePreviewIfNeeded() {
    if (showSeekPreview) {
      hidePreview();
    }
  }

  void hidePreview() {
    showPreview.value = false;
  }

  void _clearPreview() {
    hidePreview();
    previewIndex.value = null;
    videoShot = null;
    for (final i in previewCache.values) {
      i?.dispose();
    }
    previewCache.clear();
  }

  /// 上游的 getVideoShot 与之并存的 ensureVideoShot（本 fork）：
  /// ensureVideoShot 会做 _canUseSeekPreview 守卫 + 迟到响应丢弃，
  /// 保留本 fork 版本，删除上游的简单版避免命名冲突。
  int _screenshotState = 0;
  Future<void> takeScreenshot() async {
    if (_screenshotState > 0) return;
    _screenshotState = 1;
    SmartDialog.showToast('截图中');
    final image = await videoPlayerController?.screenshot();
    if (image != null) {
      SmartDialog.showToast('点击弹窗或按 Enter 保存截图');
      await showDialog(
        context: Get.context!,
        requestFocus: true,
        builder: (context) {
          Future<void> save() async {
            if (_screenshotState > 1) return;
            _screenshotState = 2;
            final bytes = await image.toByteData(format: .png);
            if (bytes != null) {
              final time = DurationUtils.formatDuration(
                positionInMilliseconds / 1000,
              ).replaceAll(':', '-');
              ImageUtils.saveByteImg(
                bytes: bytes.buffer.asUint8List(),
                fileName: 'screenshot_${cid}_$time',
              );
            } else {
              SmartDialog.showToast('保存失败');
            }
            Get.back();
          }

          return Focus(
            autofocus: true,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent) {
                final key = event.logicalKey;
                if (key == .keyS || key == .enter || key == .numpadEnter) {
                  save();
                  return .handled;
                }
              }
              return .ignored;
            },
            child: GestureDetector(
              onTap: save,
              child: Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: min(MediaQuery.widthOf(context) / 3, 350),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          width: 5,
                          color: ColorScheme.of(context).surface,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: RawImage(image: image),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
      image.dispose();
    } else {
      SmartDialog.showToast('截图失败');
    }
    _screenshotState = 0;
  }

  void onPopInvokedWithResult(
    bool didPop,
    Object? result, {
    bool pauseOnPop = true,
  }) {
    if (didPop) {
      if (pauseOnPop && playerStatus.isPlaying) {
        pause();
      }

      setPlayCallBack(null);

      return;
    }

    if (controlsLock.value) {
      onLockControl(false);
      return;
    }
    if (isFullScreen.value) {
      triggerFullScreen(status: false);
      return;
    }
    Get.back();
  }
}
