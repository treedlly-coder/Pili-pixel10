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

final class _StartupProbe {
  late final Future<NetworkSource?> request;
  NetworkSource? result;
}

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
    if (!verified && _needsWifi?.call() == true) {
      _denied = true;
      _attempt?.finish(PlayOutcome.blocked);
      if (_watchStartup) {
        _stopWatchingStartup();
        _openReport?.refresh = '仅 Wi-Fi，等待手动播放';
      }
      _onBlocked?.call();
      return false;
    }
    return true;
  }

  void _forgetGuard() {
    _openedTracks.clear();
    _badTracks.clear();
    _sourceValid = _needsWifi = null;
    _cancelAdjacent = _onBlocked = null;
    _freshTracks = null;
    _onFreshOpen = null;
    _finishLookup();
    _renewPrepared = null;
    _startupFallback = null;
    _watchStartup = false;
    _resetFocusFailure();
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
    bool earlyRenewal = false,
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
    _openedTracks.clear();
    _badTracks.clear();
    _openReport = null;
    _selectionResult = '';
    _freshTracks = freshTracks;
    _earlyRenewal = earlyRenewal;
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
      if (!isLive && dataSource is NetworkSource &&
          playbackResume?.hasUserTarget != true) {
        final main = dataSource;
        final alt = startupFallback;
        if (alt != null && _routes.preferBackup(_key(main), _key(alt), PixelRuntime.elapsed)) {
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
      _followingStart = _watchStartup && attempt?.feed == PlayFeed.following &&
          (entry == PlayEntry.manual || entry == PlayEntry.automatic);
      _openReport = PixelRuntime.lastOpen = _watchStartup
          ? OpenReport(entry, _motion.target.inMilliseconds,
              dataSource.audioSource?.isNotEmpty == true, startupFallback != null)
          : null;
      _resetFocusFailure();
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
      if (preferred && _sourceValid?.call() != false) {
        _onFreshOpen?.call(this.dataSource as NetworkSource);
      }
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

      if (autoFullScreenFlag && autoEnterFullScreen) {
        triggerFullScreen(status: true);
      }

      await _initializePlayer(serial);
      if (serial != _sourceSerial || _playerCount <= 0) return;
      onInit?.call();
      if (_pendingOpenError && _videoPlayerController != null) {
        _pendingOpenError = false;
        _scheduleRetry(_videoPlayerController!, network: _networkSignal);
      }
    } catch (err, stackTrace) {
      if (serial != _sourceSerial) return;
      final openingFailed = _openingSerial == serial && _loadedSerial != serial;
      _loadedSerial = _openingSerial = null;
      _cancelRetry();
      if (openingFailed && attempt?.canRenew == true && _renewPrepared != null &&
          _videoPlayerController != null && !_appHidden && _playOwner != null && _autoPlay) {
        _scheduleRetry(_videoPlayerController!, openFailed: true);
        return;
      }
      attempt?.recordFailure(openingFailed ? 'V02 打开媒体' : 'V01 初始化', _openReport);
      attempt?.finish(PlayOutcome.failed);
      _endTrace();
      dataStatus.value = DataStatus.error;
      if (!_appHidden && visible && _playOwner != null) {
        PixelRuntime.playbackIssue = openingFailed ? 'V02 打开媒体' : 'V01 初始化';
        SmartDialog.showToast(openingFailed ? 'V02 媒体打开失败' : 'V01 播放器初始化失败');
      }
      if (kDebugMode) {
        debugPrint(stackTrace.toString());
        debugPrint('plPlayer err:  $err');
      }
    } finally {
      if (serial == _sourceSerial) {
        _processing = false;
        await _updatePlaybackResume();
      }
    }
  }

  Future<Player>? _creating;

  Future<Player> _createOnce(PixelPlayback? trace) async {
    try {
      final player = await _initPlayer(trace);
      if (_playerCount == 0) {
        _removeListeners();
        _videoController = null;
        unawaited(player.dispose());
      } else {
        _videoPlayerController = player;
      }
      return player;
    } finally {
      _creating = null;
    }
  }

  Future<Player> _initPlayer(PixelPlayback? trace) async {
    assert(_videoPlayerController == null);
    if (PlatformUtils.isMobile && Pref.enableAppVolume) {
      // 移动平台应用内音量模式：初始化系统音量
      try {
        final level = await PixelVolume.read().timeout(const Duration(milliseconds: 350));
        if (level != null) systemVolume.value = level.value;
      } catch (_) {
        // A failed volume read must not abort video output creation.
      }
      // 从持久化存储读取应用内音量
      _gain.select(Pref.appVolume, Pref.enableVolumeBoost);
      volume.value = _gain.target;
    }
    final config = PixelEngine.options();
    final start = PixelRuntime.elapsed;
    final idle = PixelRuntime.enabled && !isLive
        ? await PixelEngine.instance.take(config, trace) : null;

    Future<Player> attach(Player player, bool warmed) async {
      final outputAt = PixelRuntime.elapsed;
      trace?.warmed = warmed;
      trace?.engineMs = outputAt - start;
      try {
        await _connectOutput(player);
        trace?.outputMs = PixelRuntime.elapsed - outputAt;
        return player;
      } catch (_) {
        _videoController = null;
        _removeListeners();
        unawaited(player.dispose().catchError((_) {}));
        rethrow;
      }
    }

    if (idle != null) {
      try {
        return await attach(idle, true);
      } catch (_) {
        trace?.warmStatus = '输出初始化失败';
        if (_playerCount == 0) rethrow;
        // Retry once with an ordinary unprepared player.
      }
    }
    return attach(await PixelEngine.create(config), false);
  }

  Future<void> _connectOutput(Player player) async {

    // >100% 的音量走 af 增益+限幅，避免直接放大 mpv volume 导致削波
    await setVolumeCapped(
      player,
      isMuted ? 0 : PlatformUtils.isMobile
          ? (Pref.enableAppVolume ? _gain.output : Pref.playerVolume / 100)
          : volume.value,
    );

    assert(_videoController == null);
    // Android creates its Surface in the video controller's on-load hook.
    if (PixelRuntime.enabled) {
      player.onLoadHooks.add(() {
        if (_openingSerial != _sourceSerial || !identical(player, _videoPlayerController)) return;
        _surfaceSerial = _sourceSerial;
        _trace?.surfaceStart(PixelRuntime.elapsed);
      });
    }
    _videoController = await VideoController.create(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: hwdec != null,
        androidAttachSurfaceAfterVideoParameters: false,
        hwdec: hwdec,
      ),
    );

    if (Platform.isAndroid) {
      if (PixelRuntime.enabled) {
        player.onLoadHooks.add(() {
          if (_surfaceSerial != _sourceSerial || !identical(player, _videoPlayerController)) return;
          _trace?.surfaceEnd(PixelRuntime.elapsed);
        });
      }
      // Avoid sizing the surface using mpv's idle window between media loads.
      player.setProperty('force-window', 'no');
    }

    player.setMediaHeader(userAgent: BrowserUa.pc, referer: HttpString.baseUrl);

    _startListeners(player);
  }

  Map<String, String> get buffer => Pref.initBuffer(_playbackSpeed.value);
  late final liveBuffer = Pref.initLiveBuffer();

  // 配置播放器
  int? _vodCandidate(String source, int? bits) {
    if (!PixelRuntime.enabled || !_autoPlay || isLive) return null;
    return VodBuffer.forwardBytes(
      wifi: true, // Eligibility only. Confirm connectivity immediately before open.
      custom: Pref.customVodBuffer,
      live: isLive,
      source: source,
      bitsPerSecond: bits,
      speed: playbackSpeed,
    );
  }

  void _recordPolicy(PixelPlayback? trace, Map<String, String> extras,
      int? candidate, int? forward, {bool retry = false}) {
    if (trace == null) return;
    trace.forwardBytes = int.tryParse(extras['demuxer-max-bytes'] ?? '');
    trace.expanded = forward != null;
    if (retry) trace.retries++;
    final policy = Pref.customVodBuffer ? '手动固定'
        : forward != null ? 'Wi-Fi 自动扩容'
        : candidate == null
            ? VodBuffer.defaultReason(dataSource.videoSource, trace.bits, playbackSpeed)
            : '未确认 Wi-Fi';
    trace.bufferPolicy = retry ? '重试 · $policy' : policy;
  }

  Future<bool> _createVideoController(
    DataSource dataSource,
    Duration? seekTo,
    Volume? volume,
    int? rotate,
    VodRequest? request,
    int? videoBitsPerSecond,
    PlayEntry entry,
    int? tapAt,
    int? priorAddressMs,
    bool manualReload,
  ) async {
    isBuffering.value = false;
    _heartDuration = 0;
    position.value = seekTo?.inSeconds ?? 0;
    buffered.value = 0;

    var player = _videoPlayerController;
    final serial = _sourceSerial;
    final trace = _trace = PixelRuntime.enabled && _autoPlay && !isLive
        ? PixelPlayback(PixelRuntime.elapsed, reused: player != null,
            addressMs: request?.addressMs ?? priorAddressMs, requestStart: request?.start)
        : null;
    if (trace != null) {
      trace.attempt = _attempt;
      if (_attempt?.renewed == true) trace.retries = 1;
      trace.entry = entry;
      trace.tapAt = tapAt;
      trace.bits = videoBitsPerSecond;
      trace.speed = playbackSpeed;
    }
    if (player == null) {
      final pending = _creating ??= _createOnce(trace);
      player = _watchStartup ? await pending.timeout(const Duration(seconds: 8)) : await pending;
      if (serial != _sourceSerial) return false;
      if (_playerCount == 0) return _abandonOpen();
      if (trace != null) {
        unawaited(_firstFrame(_videoController!, serial, trace));
      }
    }

    // Use a new map for every source. Never grow the backward cache or
    // leak the previous file's byte budget into the next item or live stream.
    final candidate = _vodCandidate(dataSource.videoSource, videoBitsPerSecond);
    int? forward;
    if (candidate != null || _needsWifi?.call() == true) {
      final intent = _playIntent;
      final owner = _playOwner;
      forward = await VodBuffer.confirm(candidate ?? 0, _wifiCheck);
      if (serial != _sourceSerial) return false;
      if (intent != _playIntent || owner == null ||
          owner != _playOwner || _appHidden || _playerCount == 0 ||
          !identical(player, _videoPlayerController)) return _abandonOpen();
    }
    if (!_checkOpen(manualReload || forward != null)) return false;
    if (candidate == null || Pref.customVodBuffer) forward = null;
    _sourceBits = videoBitsPerSecond;
    final Map<String, String> extras = {
      if (isLive) ...liveBuffer else ...buffer,
      if (forward != null) 'demuxer-max-bytes': forward.toString(),
      'video-rotate': ?rotate?.toString(),
    };

    _recordPolicy(trace, extras, candidate, forward);
    final video = _inputUri(dataSource);
    if (dataSource.audioSource?.isNotEmpty == true) {
      audioFilterExtras(volume, map: extras);
    }

    if (PixelRuntime.enabled) {
      PixelRuntime.decoder = '—';
      PixelRuntime.voDrops = PixelRuntime.decoderDrops = null;
    }
    assert(!isLive || seekTo == null);
    _openingSerial = serial;
    _openedAt = PixelRuntime.elapsed;
    trace?.opening(_openedAt);
    PixelRuntime.playbackStep = '打开媒体';
    _rememberStartupOpen();
    final opening = player.open(
      Media(
        video,
        start: _playbackResume?.pendingTarget ?? seekTo,
        extras: extras.isEmpty ? null : extras,
      ),
      play: false,
    );
    if (_watchStartup) {
      await opening.timeout(const Duration(seconds: 8));
    } else {
      await opening;
    }
    if (serial != _sourceSerial || !identical(player, _videoPlayerController)) return false;
    trace?.opened(PixelRuntime.elapsed);
    applyVideoPictureParameters(player);
    return true;
  }

  static String _inputUri(DataSource source) {
    final video = source.videoSource;
    final audio = source.audioSource;
    if (audio == null || audio.isEmpty) return video;
    return 'edl://!no_chapters;%${video.length}%$video;'
        '!new_stream;!no_chapters;%${audio.length}%$audio';
  }

  // Only actual opens count. Never put signed URLs in a diagnostic row.
  final _openedTracks = <NetworkSource>[];
  final _badTracks = <(NetworkSource, String)>[];
  List<(NetworkSource, String)> get startupBadTracks => List.unmodifiable(_badTracks);
  List<NetworkSource> get startupOpenedTracks => List.unmodifiable(_openedTracks);
  String? get startupFailedTrack => _openReport?.failedTrack;
  bool get manualStartupRetry => startupFailed.value && !_focusFailed;
  String _selectionResult = '';
  String startupFailureReason = '起播无进展';

  void _rememberStartupOpen() {
    if (!_watchStartup) return;
    final active = dataSource;
    final failed = startupFailedTrack;
    if (failed != null && _openedTracks.isNotEmpty) {
      if (_badTracks.length == 16) _badTracks.removeAt(0);
      _badTracks.add((_openedTracks.last, failed));
    }
    if (active is NetworkSource) {
      if (_openedTracks.length == 16) _openedTracks.removeAt(0);
      _openedTracks.add(active);
    }
    _openReport?.resetTrackErrors();
  }

  void noteStartupSelection(String reason, int videos, int audios) {
    if (!_watchStartup) return;
    _selectionResult = reason;
    _openReport?.selection = '候选 视频 $videos 音频 $audios　$reason';
  }

  final startupFailed = false.obs;
  static int _focusRequest = 0;
  bool _focusFailed = false;
  bool get focusFailed => _focusFailed;
  Object? _focusRetry;
  void _resetFocusFailure() {
    _focusFailed = false;
    _focusRetry = null;
  }
  final fetchingTracks = false.obs;
  Future<NetworkSource?> Function(DataSource, bool Function())? _freshTracks;
  void Function(NetworkSource)? _onFreshOpen;
  Object? _lookup;

  // Do not silently consume the last recovery action on lifecycle loss.
  // Leave a manual entry, without starting playback or scoring a CDN failure.
  void interruptStartupLookup() {
    if (_lookup == null) return;
    _finishLookup();
    _offerStartupRetry();
  }

  void _offerStartupRetry() {
    if (!_watchStartup || _sourceValid?.call() == false) return;
    _clearStartup();
    _openReport?.refresh = '重试中断，可手动恢复';
    startupFailureReason = '重试中断';
    _attempt?.recordFailure('V03 重试中断', _openReport);
    startupFailed.value = true;
  }

  void _finishLookup() {
    _lookup = null;
    fetchingTracks.value = false;
  }
  NetworkSource? _startupFallback;
  static final _routes = StartupRoutes();
  static String _key(DataSource src) =>
      StartupRoutes.key(src.videoSource, src.audioSource);
  String _routeKey = '';
  StartupWindow? _window;
  int _armedAt = 0;
  int _openedAt = 0;
  bool _followingStart = false;
  bool _fastRetry = false, _networkSignal = false;
  int _retryAt = 0;
  bool _earlyRenewal = false;
  _StartupProbe? _probe;
  Timer? _startupTimer;
  Future<void> Function()? _deferredStartupCheck;
  bool _watchStartup = false;
  StartupMotion _motion = StartupMotion(Duration.zero);
  OpenReport? _openReport;
  bool get canRestartFromBeginning => !_focusFailed && _motion.target > Duration.zero;

  void _observeStart(Duration? value) {
    if (!_watchStartup) return;
    final moved = _motion.note(value);
    _openReport?.observed = _motion.observed;
    if (moved) {
      if (_window != null && !_appHidden && visible) {
        final now = PixelRuntime.elapsed;
        _routes.note(_routeKey, now, true, motionMs: now - _armedAt);
        if (_attempt?.initialized == true) _attempt?.finish(PlayOutcome.ready, now);
      }
      if (_lookup != null || _probe != null) _openReport?.refresh = '原线路已推进';
      _openReport?.movedMs ??= PixelRuntime.elapsed - _openedAt;
      _openReport?.advanced = true;
      final retries = _openReport?.manualRetries ?? 0;
      if (_attempt?.failureDetail != null) {
        _attempt?.recoveryDetail = retries == 0
            ? '原播放随后已推进' : '手动重试 $retries 次　已恢复播放';
      }
      PixelRuntime.playbackStep = '进度已推进';
      _stopWatchingStartup();
    }
  }

  // Inactive can mean a notification shade without a pause/resume pair.
  // Only the foreground page can consume the expired check. Never call play()
  // here: real background transitions belong to the existing pause handler.
  void onVideoLifecycle(AppLifecycleState state) {
    visible = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.inactive) return;
    if (!visible) {
      if (_window != null && _lookup == null) _cancelRetry();
      return;
    }
    final check = _deferredStartupCheck;
    _deferredStartupCheck = null;
    if (check != null) unawaited(check());
  }

  void _clearStartup() {
    _deferredStartupCheck = null;
    if (_probe != null && _lookup == null && _openReport?.advanced != true) _openReport?.refresh = '提前结果未使用';
    _probe = null;
    _window = null;
    _startupTimer?.cancel();
    _startupTimer = null;
  }

  void _stopWatchingStartup() {
    _openedTracks.clear();
    _badTracks.clear();
    _clearStartup();
    _watchStartup = false;
    _freshTracks = null;
    _onFreshOpen = null;
    _finishLookup();
    _startupFallback = null;
    _resetFocusFailure();
    startupFailed.value = false;
  }

  bool _stalledStart(Player player) {
    if (!_watchStartup || isLive || player.state.completed ||
        isSeeking.value || _playbackResume?.hasUserTarget == true) return false;
    _observeStart(_nativePosition ?? player.state.position);
    return _watchStartup;
  }

  // MPV can report playing before it receives either track. Do not rely on
  // buffering, bytes cached, or on a particular native error message.
  void _watchStart(Player player, {int? protectedHigh}) {
    _clearStartup();
    if (!_watchStartup || isLive || _playOwner == null) return;
    final owner = _playOwner;
    _armedAt = PixelRuntime.elapsed;
    final window = StartupWindow(_motion.target.inMilliseconds);
    _window = window;
    if (protectedHigh != null) window.sample(protectedHigh, 0);
    final first = StartupWindow.firstCheck(
        backup: _startupFallback != null, retried: _retryUsed || protectedHigh != null);
    final fetch = _freshTracks;
    final report = _openReport;
    final early = protectedHigh == null && _earlyRenewal && _startupFallback == null && !_retryUsed &&
        _freshTracks != null && _openReport?.lookups == 0 && _needsWifi?.call() != true;
    var nextCheck = early
        ? (_followingStart ? StartupWindow.followingProbeMs : StartupWindow.probeMs)
        : first;
    final ticket = resumeTicket;
    bool sameWatch() => identical(window, _window) && _watchStartup &&
        owner == _playOwner && ticket == resumeTicket && _playerCount > 0 &&
        _loadedSerial == _sourceSerial && identical(player, _videoPlayerController) &&
        _sourceValid?.call() != false;
    bool current() => canResume(ticket) && sameWatch();
    Future<void> check() async {
      if (!identical(window, _window)) return;
      _startupTimer = null;
      // Retain the original deadline, buffer samples, probe and retry budget.
      // A source/intent change also invalidates a check parked while inactive.
      if ((!visible || WidgetsBinding.instance.lifecycleState == AppLifecycleState.inactive) &&
          !_appHidden && sameWatch()) {
        _deferredStartupCheck = check;
        if (report != null) report.deferredChecks++;
        return;
      }
      if (!current() || !_stalledStart(player)) return;
      final elapsed = PixelRuntime.elapsed - _armedAt;
      final ms = elapsed < nextCheck ? nextCheck : elapsed;
      // Speculate on metadata only. Do not stop the original connection.
      final silent = !window.hasGrowth && _trace?.frameMs == null &&
          _trace?.restartMs == null && (_motion.observed ?? 0) <= _motion.target.inMilliseconds;
      if (early && silent && !_processing && !_retryUsed && _probe == null &&
          ms < first && fetch != null && report != null && _needsWifi?.call() != true) {
        final probe = _probe = _StartupProbe();
        // This callback only validates an already requested metadata reply.
        // Losing focus must not turn a good reply into a second network call.
        // Starting a request or opening media still requires canResume().
        bool valid() {
          final state = WidgetsBinding.instance.lifecycleState;
          return identical(probe, _probe) && sameWatch() &&
              (state == AppLifecycleState.resumed || state == AppLifecycleState.inactive);
        }
        report.lookups++;
        report.probeMs = ms;
        report.refresh = '提前请求中';
        probe.request = () async {
          try {
            final pair = await fetch(dataSource, valid).timeout(const Duration(seconds: 3));
            if (!valid()) return null;
            probe.result = pair;
            report.refresh = pair == null ? '无匹配轨道或有效地址' : '提前取回';
            return pair;
          } catch (e) {
            if (valid()) report.refresh = e is TimeoutException ? '取址超时' : '取址失败';
            return null;
          }
        }();
      }
      final ready = _probe?.result;
      final quick = silent && ready != null && !_expiredTracks(ready) &&
          !_missesFailedTrack(ready) &&
          (ready.videoSource != dataSource.videoSource || ready.audioSource != dataSource.audioSource);
      if (_processing || !window.due(ms, backup: _startupFallback != null || quick,
          retried: _retryUsed)) {
        nextCheck = StartupWindow.nextCheckAfter(ms);
        _startupTimer = Timer(Duration(milliseconds: nextCheck - ms), check);
        return;
      }
      if (!_retryUsed) {
        await _retryStartup(player, quick ? '无进展且新址就绪' : '无进展', ms);
      } else {
        _showStartupFailure();
      }
    }
    _startupTimer = Timer(Duration(milliseconds: nextCheck), check);
  }

  void _showStartupFailure([String reason = '起播无进展']) {
    _routes.note(_routeKey, PixelRuntime.elapsed, false);
    _clearStartup();
    startupFailureReason = reason;
    PixelRuntime.playbackIssue = 'V03 $reason';
    _attempt?.recordFailure('V03 $reason', _openReport);
    _attempt?.finish(PlayOutcome.failed);
    startupFailed.value = true;
  }

  bool _missesFailedTrack(NetworkSource next) {
    final failed = startupFailedTrack;
    return ((failed == '视频' || failed == '双轨') && next.videoSource == dataSource.videoSource) ||
        ((failed == '音频' || failed == '双轨') && next.audioSource == dataSource.audioSource);
  }

  bool _expiredTracks(NetworkSource next) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    bool stale(String? url) => url != null && url.startsWith('https://') &&
        !validMediaAddress(url, now);
    return stale(next.videoSource) || stale(next.audioSource);
  }

  Future<void> _retryStartup(Player player, String reason, int elapsedMs) async {
    if (_retryUsed || _processing || !_stalledStart(player)) return;
    final serial = _sourceSerial;
    final owner = _playOwner;
    _retryUsed = true;
    _openReport?.trigger = reason;
    _openReport?.triggerMs = elapsedMs;
    final alt = _startupFallback;
    if (alt == null || _missesFailedTrack(alt) || _expiredTracks(alt)) {
      if (_freshTracks != null) {
        await _lookupStartup();
        return;
      }
      if (alt != null || startupFailedTrack != null) {
        _showStartupFailure(alt != null && _expiredTracks(alt)
            ? '备用地址已过期' : '备用未覆盖故障轨道');
        return;
      }
    }
    PixelRuntime.playbackIssue = _startupFallback == null
        ? 'V03 原线路重试' : 'V03 备用线路重试';
    try {
      await _reload(startup: true);
    } catch (_) {
      if (serial == _sourceSerial && owner == _playOwner && !_appHidden &&
          identical(player, _videoPlayerController) && _stalledStart(player)) {
        _showStartupFailure('备用打开失败');
      }
    }
  }

  Timer? _retry;
  bool _retryUsed = false;
  int _playIntent = 0;

  void _cancelRetry({bool keepWindow = false}) {
    if (keepWindow) {
      _deferredStartupCheck = null;
      _startupTimer?.cancel();
      _startupTimer = null;
    } else {
      _clearStartup();
    }
    _networkSignal = false;
    _retry?.cancel();
    _retry = null;
  }

  void _scheduleRetry(Player player, {bool openFailed = false, bool network = false}) {
    final owner = _playOwner;
    final serial = _sourceSerial;
    final intent = _playIntent;
    if (_lookup != null || _focusFailed) return;
    final fast = network && _watchStartup && (_startupFallback != null || _followingStart);
    if (_retryUsed || owner == null || _appHidden ||
        (!_autoPlay && !playerStatus.isPlaying)) return;
    final armedAtStart = _watchStartup;
    _networkSignal = network || (_retry != null && _networkSignal);
    final delay = armedAtStart && _followingStart && network ? 450 :
        StartupWindow.errorDelay(startup: armedAtStart, network: network,
            backup: _startupFallback != null);
    final deadline = PixelRuntime.elapsed + delay;
    if (_retry != null && (!fast || _fastRetry || deadline >= _retryAt)) return;
    _retry?.cancel();
    _fastRetry = fast;
    _retryAt = deadline;
    _retry = Timer(Duration(milliseconds: delay), () async {
      _retry = null;
      if (_retryUsed || (armedAtStart && !_watchStartup)) return;
      if (armedAtStart && !openFailed &&
          _window?.growing(PixelRuntime.elapsed - _armedAt) == true) return;
      final renew = _renewPrepared;
      final row = _attempt;
      final stalePrepared = renew != null && row?.canRenew == true &&
          (openFailed || !player.state.playing || isBuffering.value);
      if (!stalePrepared && _watchStartup && !_retryUsed &&
          identical(player, _videoPlayerController) && owner == _playOwner &&
          canResume((serial, intent)) && _sourceValid?.call() != false) {
        await _retryStartup(player, _networkSignal ? '明确网络错误' : '打开或读取错误',
            PixelRuntime.elapsed - _armedAt);
        return;
      }
      if (!canRetrySource(sameSource: serial == _sourceSerial &&
              identical(player, _videoPlayerController) && intent == _playIntent,
          foreground: visible && !_appHidden && _playOwner == owner,
          stalled: isLive ? !player.state.playing || isBuffering.value : stalePrepared ||
              isBuffering.value && buffered.value == 0)) return;
      if (_watchStartup && !stalePrepared) return;
      _retryUsed = true;
      SmartDialog.showToast('视频加载失败，正在重试');
      try {
        if (stalePrepared && row != null && row.claimRenewal()) {
          bool current() => serial == _sourceSerial && _playOwner == owner &&
              identical(player, _videoPlayerController) && intent == _playIntent &&
              visible && !_appHidden && _playerCount > 0 && _sourceValid?.call() == true;
          if (!current()) {
            row.finish(PlayOutcome.abandoned);
            return;
          }
          if (_needsWifi?.call() == true) {
            final ok = await VodBuffer.confirm(0, _wifiCheck);
            if (!current()) {
              row.finish(PlayOutcome.abandoned);
              return;
            }
            if (!_checkOpen(ok != null)) {
              dataStatus.value = DataStatus.none;
              return;
            }
          }
          await renew(current);
          return;
        }
        await refreshPlayer();
      } catch (_) {
        if (serial == _sourceSerial && _playOwner == owner && !_appHidden) {
          _attempt?.finish(PlayOutcome.failed);
          SmartDialog.showToast('重试失败，请检查网络');
        }
      }
    });
  }

  // Only explicit startup retries and the single no-backup watchdog retry
  // enter here. Never run a page reload or consume a next-episode URL.
  Future<void> _lookupStartup({bool fromBeginning = false}) async {
    final player = _videoPlayerController;
    final fetch = _freshTracks;
    final owner = _playOwner;
    final ticket = resumeTicket;
    final report = _openReport;
    if (fetch == null || owner == null || player == null || report == null ||
        _lookup != null || _processing || !_watchStartup || isLive) return;
    final job = Object();
    final before = _window?.highWater;
    bool current() => identical(job, _lookup) && owner == _playOwner &&
        identical(player, _videoPlayerController) && canResume(ticket) &&
        _watchStartup && _sourceValid?.call() != false;
    _lookup = job;
    try {
      if (!current() || !_stalledStart(player)) return;
      if (manualStartupRetry) {
        report.manualRetries++;
        _attempt?.recoveryDetail = '手动重试 ${report.manualRetries} 次　尚未确认推进';
      }
      _cancelRetry(keepWindow: true);
      _retryUsed = true;
      fetchingTracks.value = true;
      if (_needsWifi?.call() == true) {
        final wifi = await VodBuffer.confirm(0, _wifiCheck);
        if (!current() || !_checkOpen(wifi != null)) return;
      }
      if (!current() || !_stalledStart(player)) return;
      final probe = _probe;
      if (probe == null) {
        report.lookups++;
        report.refresh = '请求中';
      }
      report.change = '—';
      PixelRuntime.playbackStep = '重新请求音视频地址';
      final previous = dataSource;
      NetworkSource? fresh;
      try {
        if (probe != null) {
          fresh = await probe.request;
          if (!current() || !_stalledStart(player)) return;
          // A speculative reply may predate identification of the bad track.
          if (fresh != null && (_missesFailedTrack(fresh) || _expiredTracks(fresh))) {
            fresh = null;
          }
          if (fresh == null) {
            // A speculative miss is not a failed recovery. Drop its token
            // before the one foreground lookup so late replies are inert.
            _probe = null;
            if (!startupFailed.value && _protectOriginal(player, before, null)) return;
            if (_needsWifi?.call() == true) {
              final wifi = await VodBuffer.confirm(0, _wifiCheck);
              if (!current() || !_checkOpen(wifi != null) || !_stalledStart(player)) return;
            }
            report.lookups++;
            report.refresh = '请求中';
          }
        }
        if (fresh == null) {
          _selectionResult = '';
          report.selection = null;
          fresh = await fetch(previous, current).timeout(const Duration(seconds: 8));
        }
      } on TimeoutException {
        report.refresh = '取址超时';
      } catch (_) {
        report.refresh = '取址失败';
      }
      if (!identical(job, _lookup)) return;
      if (!current() || !_stalledStart(player)) {
        report.refresh = '已忽略过期结果';
        return;
      }
      if (!startupFailed.value && _protectOriginal(player, before, fresh)) return;
      if (fresh == null || _missesFailedTrack(fresh)) {
        if (fresh != null) {
          report.refresh = '故障轨道无替代地址';
        } else if (report.refresh == '请求中') {
          report.refresh = _selectionResult.isEmpty ? '无匹配轨道或有效地址' : _selectionResult;
        }
        _showStartupFailure(report.refresh);
        return;
      }
      String change(String? a, String? b) => a == b ? '相同'
          : Uri.tryParse(a ?? '')?.host == Uri.tryParse(b ?? '')?.host
              ? '同节点新地址' : '换节点';
      report.change = '视频 ${change(previous.videoSource, fresh.videoSource)}'
          '${report.split ? "　音频 ${change(previous.audioSource, fresh.audioSource)}" : ""}';
      report.refresh = '已取回';
      await _reload(startup: true, fromBeginning: fromBeginning, replacement: fresh);
    } catch (_) {
      if (identical(job, _lookup) && identical(player, _videoPlayerController) &&
          owner == _playOwner && ticket.$1 == _sourceSerial && !_appHidden &&
          visible && _watchStartup && _sourceValid?.call() != false) {
        report.refresh = '重开失败';
        _showStartupFailure('重开失败');
      }
    } finally {
      if (identical(job, _lookup)) {
        if (_watchStartup && _startupTimer == null && !startupFailed.value &&
            owner == _playOwner && ticket.$1 == _sourceSerial) {
          interruptStartupLookup();
        } else {
          _finishLookup();
        }
      }
    }
  }

  bool _protectOriginal(Player player, int? before, NetworkSource? fresh) {
    final high = _window?.highWater;
    if (before == null || high == null || high <= before) return false;
    // No open was issued. Restore the unused recovery and keep a resolved
    // response only for this watch. A seek, pause or source change drops it.
    _finishLookup();
    _retryUsed = false;
    _watchStart(player, protectedHigh: high);
    if (fresh != null) {
      _probe = _StartupProbe()
        ..result = fresh
        ..request = Future<NetworkSource?>.value(fresh);
    }
    _openReport?.refresh = '原线路缓冲恢复，未切换';
    return true;
  }

  Future<void> _retryFocus() async {
    final owner = _playOwner;
    final ticket = resumeTicket;
    bool current() => _focusFailed && _watchStartup && _sourceValid?.call() != false &&
        owner != null && owner == _playOwner && canResume(ticket);
    if (_focusRetry != null || !current()) return;
    final job = _focusRetry = Object();
    try {
      if (_needsWifi?.call() == true) {
        final wifi = await VodBuffer.confirm(0, _wifiCheck);
        if (!current() || !_checkOpen(wifi != null)) return;
      }
      await _rawPlay();
    } finally {
      if (identical(job, _focusRetry)) _focusRetry = null;
    }
  }

  Future<void> refreshPlayer() {
    if (_lookup != null) return Future<void>.value();
    if (_focusFailed) return _retryFocus();
    if (startupFailed.value && _freshTracks != null) return _lookupStartup();
    // Tapping the startup spinner must not cancel a pending probe, restart
    // the deadline or reopen the same URL. V03 remains actionable above.
    if (_watchStartup && !startupFailed.value &&
        (_window != null || _retry != null || _openReport?.changing == true)) {
      return Future<void>.value();
    }
    return _reload();
  }

  Future<void> restartFromBeginning() async {
    if (!startupFailed.value || !canRestartFromBeginning) return;
    if (_freshTracks != null) {
      await _lookupStartup(fromBeginning: true);
      return;
    }
    await _reload(fromBeginning: true);
  }

  Future<void> _reload({bool startup = false, bool fromBeginning = false,
      NetworkSource? replacement}) async {
    final ctr = _videoPlayerController;
    final owner = _playOwner;
    if (_loadedSerial != _sourceSerial ||
        ctr == null || ctr.current.isEmpty || _processing ||
        _appHidden || owner == null || !visible) return;
    if (startup && !_stalledStart(ctr)) return;
    final before = _window?.highWater;
    _cancelRetry(keepWindow: startup);
    final serial = _sourceSerial;
    final intent = ++_playIntent;
    bool ownsReload() => serial == _sourceSerial && intent == _playIntent &&
        identical(ctr, _videoPlayerController) && owner == _playOwner &&
        _playerCount > 0;
    bool current() => ownsReload() && visible && !_appHidden;
    // A direct backup has no _lookup finally block. If visibility was lost
    // while waiting, leave one manual action instead of a dead spinner.
    bool canContinue() {
      if (!ownsReload()) return false;
      if (visible && !_appHidden && (!startup || canResume((serial, intent)))) return true;
      if (startup && _lookup == null) _offerStartupRetry();
      return false;
    }
    var media = ctr.current.last;
    if (!isLive) {
      final candidate = _vodCandidate(dataSource.videoSource, _sourceBits);
      int? forward;
      if (candidate != null || _needsWifi?.call() == true) {
        forward = await VodBuffer.confirm(candidate ?? 0, _wifiCheck);
        if (!canContinue()) return;
      }
      if (!_checkOpen(forward != null)) return;
      if (startup && (!canResume((serial, intent)) || !_stalledStart(ctr) ||
          _sourceValid?.call() == false ||
          (!startupFailed.value && _protectOriginal(ctr, before, replacement)))) return;
      if (candidate == null || Pref.customVodBuffer) forward = null;
      // Rebuild the buffer keys even when offline. Preserve audio and rotation.
      final extras = <String, String>{
        ...?media.extras, ...buffer,
        if (forward != null) 'demuxer-max-bytes': forward.toString(),
      };
      media = media.copyWith(
        start: fromBeginning ? Duration.zero : _playbackResume?.pendingTarget ??
            (_watchStartup ? _motion.target : ctr.state.position),
        extras: extras,
      );
      _closeCacheWindow();
      _recordPolicy(_trace, extras, candidate, forward, retry: true);
    }
    if (!current()) return;
    if (startup) {
      // Re-evaluate both tracks after the last await, before committing
      // the source. A second track can fail during the network check.
      var alt = replacement ?? _startupFallback;
      if (replacement == null && alt != null) {
        if (startupFailedTrack == '音频') {
          alt = NetworkSource(videoSource: dataSource.videoSource, audioSource: alt.audioSource);
        } else if (startupFailedTrack == '视频') {
          alt = NetworkSource(videoSource: alt.videoSource, audioSource: dataSource.audioSource);
        }
      }
      if (alt != null && _expiredTracks(alt)) {
        _showStartupFailure('重试地址已过期');
        return;
      }
      if (alt == null ? startupFailedTrack != null : _missesFailedTrack(alt)) {
        _showStartupFailure('故障轨道无替代地址');
        return;
      }
      _clearStartup();
      if (alt != null) {
        _routes.note(_routeKey, PixelRuntime.elapsed, false);
        _routeKey = _key(alt);
        dataSource = alt;
        media = media.copyWith(uri: _inputUri(alt));
        _startupFallback = null;
      }
    }
    if (fromBeginning) {
      if (!startupFailed.value || !canResume((serial, intent))) return;
      _playbackResume?.cancel();
      position.value = 0;
    }
    if (_watchStartup) {
      _motion = StartupMotion(media.start ?? Duration.zero);
      final report = _openReport;
      if (report != null) {
        report.reopens++;
        report.route = fromBeginning ? '手动从头' : replacement != null
            ? (startupFailed.value ? '手动重新取址' : '自动重新取址')
            : !startup ? '手动重试'
            : media.uri != ctr.current.last.uri ? '备用线路' : '原线路';
        report.observed = null;
      }
    }
    startupFailed.value = false;
    final openingReport = _watchStartup ? _openReport : null;
    openingReport?.changing = true;
    try {
      _rememberStartupOpen();
      final opening = ctr.open(media, play: false);
      if (startup) {
        await opening.timeout(const Duration(seconds: 8));
      } else {
        await opening;
      }
    } finally {
      openingReport?.changing = false;
    }
    if (!canContinue()) return;
    if (startup && current() && _sourceValid?.call() != false) {
      final active = dataSource;
      if (active is NetworkSource) _onFreshOpen?.call(active);
    }
    if (current() && (!(startup || fromBeginning) || (canResume((serial, intent)) &&
        _watchStartup && _sourceValid?.call() != false))) await _rawPlay();
  }

  // 开始播放
  Future<void> _initializePlayer(int serial) async {
    if (_instance == null) return;
    // 设置倍速
    if (_videoPlayerController != null) {
      final speed = isLive ? 1.0 : playbackSpeed;
      if (_videoPlayerController!.state.rate != speed) {
        await setPlaybackSpeed(speed);
      }
    }
    if (serial != _sourceSerial || _playerCount <= 0) return;
    _initVideoFit();

    // 自动播放
    if (_autoPlay) {
      playIfExists();
    }
  }

  List<StreamSubscription>? _subscriptions;
  final _positionListeners = PlaybackListeners<Duration>();
  final _statusListeners = PlaybackListeners<PlayerStatus>();

  Timer? _wakeLockTimer;

  void _startWakeLockTimer() {
    _wakeLockTimer?.cancel();
    _wakeLockTimer = Timer(
      const Duration(milliseconds: 500),
      _stopWakeLock,
    );
  }

  void _stopWakeLockTimer() {
    _wakeLockTimer?.cancel();
    _wakeLockTimer = null;
  }

  void _stopWakeLock() {
    WakelockPlus.disable();
    _updatePlaybackState(debugLabel: 'onVideoPaused');
  }

  void _updatePlaybackState({Duration? position, String? debugLabel}) {
    final current = _videoPlayerController;
    if (current == null || _playerCount <= 0) return;
    videoPlayerServiceHandler?.onUpdateState(
      playerStatus,
      isBuffering.value,
      isLive,
      position: position ?? current.state.position,
      speed: playbackSpeed,
      debugLabel: debugLabel,
    );
  }

  // Stream metadata is incomplete on some live and legacy single-file URLs.
  // Read native values only on format changes and playback start, never per frame.
  bool _checkVideo(NativePlayer player) {
    if (player != _videoPlayerController) return false;
    String? property(String key) {
      try {
        return player.getProperty(key);
      } catch (_) {
        return null;
      }
    }

    final fps = double.tryParse(property('container-fps') ?? '');
    final width = property('width');
    final height = property('height');
    final trace = _trace;
    if (trace != null && trace.paramsMs == null && trace.lateParamsMs == null &&
        (int.tryParse(width ?? '') ?? 0) > 0 &&
        (int.tryParse(height ?? '') ?? 0) > 0) {
      trace.parameters(PixelRuntime.elapsed);
    }
    final valid =
        PixelVideo.fits(
          width: width,
          height: height,
          fps: fps,
        ) &&
        PixelVideo.sdr(property('video-params/gamma')) &&
        PixelVideo.sdr(property('video-codec'));
    if (valid && player.state.playing) {
      _pixelFps = fps ?? 0;
      PixelRuntime.cadence(_pixelFps, player.state.rate);
    }
    if (!valid && player.state.playing) {
      unawaited(pause());
      SmartDialog.showToast('仅支持最高 1080p60 的 SDR 视频，请选择较低画质');
    }
    return valid;
  }

  double _pixelFps = 0;

  void _startListeners(NativePlayer player) {
    assert(_subscriptions == null);
    final stream = player.stream;
    bool opening() => _openingSerial == _sourceSerial &&
        identical(player, _videoPlayerController);
    bool loaded() => _loadedSerial == _sourceSerial &&
        identical(player, _videoPlayerController);
    _subscriptions = [
      if (PixelRuntime.enabled)
        player.playbackRestart.listen((_) {
          final trace = _trace;
          if (trace == null || !opening() || _surfaceSerial != _sourceSerial) return;
          if (trace.restartMs != null) return;
          trace.restart(PixelRuntime.elapsed);
          if (trace.reused && trace.restartMs != null) {
            PixelRuntime.record(trace);
            _startCacheWindow(player, trace);
          }
        }),
      stream.videoParams.listen((event) {
        if (!opening()) return;
        if ((event.dw ?? 0) > 0 && (event.dh ?? 0) > 0) {
          _trace?.parameters(PixelRuntime.elapsed);
        }
        _checkVideo(player);
      }),
      stream.size.listen((_) {
        if (opening()) _checkVideo(player);
      }),
      stream.playing.listen((bool playing) {
        if (!loaded() || playing != player.state.playing) return;
        if (playing) {
          if (_appHidden || _playOwner == null) {
            unawaited(pause());
            return;
          }
          if (!_checkVideo(player)) return;
          if (PixelRuntime.enabled) {
            _sampleTimer?.cancel();
            final source = _sourceSerial;
            _sampleTimer = Timer(const Duration(seconds: 1), () {
              if (source == _sourceSerial && !_appHidden) _sampleDecoder(player);
            });
          }
          if (!_watchStartup && _attempt?.initialized == true) {
            _attempt?.finish(PlayOutcome.ready, PixelRuntime.elapsed);
          }
          playerStatus = .playing;
          _stopWakeLockTimer();
          _updatePlaybackState();
          WakelockPlus.enable();

        } else {
          _sampleTimer?.cancel();
          _sampleDecoder(player);
          PixelRuntime.cadence();
          playerStatus = .paused;
          _startWakeLockTimer();
        }

        _statusListeners.emit(playing ? .playing : .paused);

        final seconds = player.state.position.inSeconds;
        if (seconds != 0) {
          makeHeartBeat(seconds, type: .status);
        }
      }),

      ///completed
      stream.completed.listen((bool completed) {
        if (!loaded() || !player.state.completed) return;
        if (completed) {
          _stopWatchingStartup();
          _sampleTimer?.cancel();
          _closeCacheWindow();
          PixelRuntime.cadence();
          playerStatus = .completed;
          _startWakeLockTimer();

          // A listener may synchronously reset the source for the next item.
          makeHeartBeat(-1, type: .completed);
          _statusListeners.emit(.completed);
        }
      }),

      /// position
      stream.position.listen((Duration position) {
        if (!loaded() || position != player.state.position) return;
        if (_watchStartup) _observeStart(position);
        final posInSeconds = position.inSeconds;

        unawaited(_updatePlaybackResume());
        if (posInSeconds != this.position.value) {
          if (posInSeconds == 0 && playerStatus.isPlaying) {
            _updatePlaybackState(position: position);
          }

          if (posInSeconds > 0 && player.state.playing) PixelRuntime.playbackStep = '进度已更新';
          this.position.value = posInSeconds;

          makeHeartBeat(posInSeconds);
        }

        _positionListeners.emit(position);
      }),
      stream.duration.listen((Duration duration) {
        if (!opening() || duration != player.state.duration) return;
        updateDuration(duration);
      }),
      stream.buffer.listen((Duration buffer) {
        if (!opening() || buffer != player.state.buffer) return;
        final now = PixelRuntime.elapsed;
        _window?.sample(buffer.inMilliseconds, now - _armedAt);
        if (_window?.hasGrowth == true) _openReport?.firstGrowthMs ??= now - _openedAt;
        buffered.value = buffer.inSeconds;
      }),
      stream.buffering.listen((bool buffering) {
        if (!opening() || buffering != player.state.buffering) return;
        final trace = _trace;
        if (trace != null) {
          final now = PixelRuntime.elapsed;
          trace.buffering(buffering, now);
          _sampleCache(player, trace, now);
        }
        isBuffering.value = buffering;
        if (!playerStatus.isCompleted) {
          _updatePlaybackState();
        }
      }),
      if (kDebugMode)
        stream.log.listen(((PlayerLog log) {
          if (log.level == 'error' || log.level == 'fatal') {
            Utils.reportError(
              '${log.level}: ${log.prefix}: ${log.text}\n${player.state.playlist}',
              null,
            );
          } else {
            debugPrint(log.toString());
          }
        })),
      stream.error.listen((String event) {
        if (!opening()) return;
        if (!isLive) {
          _openReport?.error(event, video: dataSource.videoSource, audio: dataSource.audioSource,
              elapsedMs: PixelRuntime.elapsed - _openedAt);
          if (_openReport?.changing == true) return;
          PixelRuntime.playbackIssue = playerErrorKind(event);
        }
        final network = _watchStartup && !_retryUsed && StartupWindow.networkError(event);
        if (network || (_watchStartup && StartupWindow.mediaOpenError(event)) ||
            event.startsWith("Failed to open https://") ||
            event.startsWith("Can not open external file https://") ||
            event.startsWith('tcp: ffurl_read returned ')) {
          if (_processing && (_attempt?.canRenew == true || _watchStartup) &&
              _loadedSerial != _sourceSerial) {
            _pendingOpenError = true;
            _networkSignal = _networkSignal || network;
          } else {
            _scheduleRetry(player, network: network);
          }
        } else if (isLive) {
          return;
        } else if (event.startsWith('Could not open codec')) {
          SmartDialog.showToast('无法加载解码器，可能会切换至软解');
        } else {
          if (event.startsWith("error running") ||
              event.startsWith("Failed to open .") ||
              event.startsWith("Cannot open") ||
              event.startsWith("Can not open")) {
            return;
          }
          if (!kDebugMode) {
            Utils.reportError('Playback error: ${redactLog(event)}');
          }
          // SmartDialog.showToast('视频加载错误, $event');
        }
      }),
    ];
  }

  /// 移除事件监听
  void _removeListeners() {
    _pixelFps = 0;
    PixelRuntime.cadence();
    _subscriptions?.forEach((e) => e.cancel());
    _subscriptions?.clear();
    _subscriptions = null;
  }

  /// 跳转至指定位置
  Future<void> seekTo(Duration position, {bool userInitiated = true}) async {
    if (_playerCount == 0) return;
    if (userInitiated) {
      _stopWatchingStartup();
      _cancelAdjacent?.call();
      predictionRevision++;
      _closeCacheWindow();
      if (_processing ||
          _nativePosition == null ||
          _playbackResume?.hasUserTarget == true) {
        (_playbackResume ??= PlaybackResume()).selectByUser(position);
        await _updatePlaybackResume();
        return;
      }
      _playbackResume?.cancel();
    } else if (_processing || _playbackResume?.hasUserTarget == true) {
      return;
    }
    await _seekPlayer(position);
  }

  Future<void> _seekPlayer(Duration position) async {
    _heartDuration = position.inSeconds;

    try {
      await _videoPlayerController?.seek(position);
    } catch (e) {
      if (kDebugMode) debugPrint('seek failed: $e');
    }
  }

  Duration? get _nativePosition {
    final player = _videoPlayerController;
    if (player == null) return null;
    try {
      final seconds = double.tryParse(player.getProperty('time-pos'));
      if (seconds == null || !seconds.isFinite || seconds < 0) return null;
      return Duration(
        microseconds: (seconds * Duration.microsecondsPerSecond).round(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void>? _updatePlaybackResume() {
    final resume = _playbackResume;
    if (_processing ||
        _playerCount == 0 ||
        dataStatus.value != DataStatus.loaded ||
        resume?.pendingTarget == null) {
      return null;
    }
    // 应用的 loaded 和 open Future 均早于原生就绪，不能用界面的预设位置确认。
    final position = _nativePosition;
    if (position == null) return null;
    if (resume!.takeUserSeek() case final target?) {
      return _seekPlayer(target);
    }
    final userSelected = resume.hasUserTarget;
    if (resume.confirm(position)) {
      _heartDuration = position.inSeconds;
      if (!userSelected) SmartDialog.showToast('已跳转至上次观看位置');
    }
    return null;
  }

  /// 设置倍速
  Future<void> setPlaybackSpeed(double speed) async {
    if (speed != playbackSpeed) {
      _cancelAdjacent?.call();
      predictionRevision++;
    }
    lastPlaybackSpeed = playbackSpeed;

    if (speed == _videoPlayerController?.state.rate) return;

    final player = _videoPlayerController;
    final serial = _sourceSerial;
    await player?.setRate(speed);
    if (serial != _sourceSerial || !identical(player, _videoPlayerController)) return;
    if (!isLive) _playbackSpeed.value = speed;
    if (playerStatus.isPlaying) PixelRuntime.cadence(_pixelFps, speed);
    _updatePlaybackState();
  }

  // 还原默认速度
  double playSpeedDefault = Pref.playSpeedDefault;
  Future<void> setDefaultSpeed() async {
    if (playbackSpeed != playSpeedDefault) {
      _cancelAdjacent?.call();
      predictionRevision++;
    }
    await _videoPlayerController?.setRate(playSpeedDefault);
    _playbackSpeed.value = playSpeedDefault;
    if (playerStatus.isPlaying) PixelRuntime.cadence(_pixelFps, playSpeedDefault);
  }

  bool _showControlsOnNextPlay = false;

  void markManualEpisodeChange() {
    if (Pref.showControlsOnManualEpisodeChange) {
      _showControlsOnNextPlay = true;
    }
  }

  bool _consumeShowControlsOnNextPlay() {
    final showControls = _showControlsOnNextPlay;
    _showControlsOnNextPlay = false;
    return showControls;
  }

  /// 底层播放：申请音频焦点 + 启动播放，不含 UI 副作用
  bool get _appHidden {
    if (!Platform.isAndroid) return false;
    final state = WidgetsBinding.instance.lifecycleState;
    return (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached);
  }

  Future<void> _rawPlay() async {
    if (_holdPlayback) return;
    if (_loadedSerial != _sourceSerial) return;
    if (_appHidden || _playOwner == null) return;
    final player = _videoPlayerController;
    if (player == null) return;
    final owner = _playOwner;
    final serial = _sourceSerial;
    final intent = ++_playIntent;
    final session = audioSessionHandler;
    bool current() => intent == _playIntent && serial == _sourceSerial &&
        identical(player, _videoPlayerController);
    PixelRuntime.playbackStep = '申请音频焦点';
    if (session != null) {
      final request = ++_focusRequest;
      final focus = session.setActive(true);
      // A timeout does not cancel a native focus request. Never abandon
      // focus acquired by a newer playback intent on the shared session.
      void releaseIfLatest(bool granted) {
        if (granted && request == _focusRequest &&
            identical(session, audioSessionHandler)) {
          unawaited(session.setActive(false));
        }
      }
      final granted = _watchStartup
          ? await focus.timeout(const Duration(seconds: 4), onTimeout: () {
              unawaited(focus.then(releaseIfLatest));
              return false;
            })
          : await focus;
      if (!current() || owner != _playOwner || _appHidden ||
          _sourceValid?.call() == false) {
        releaseIfLatest(granted);
        return;
      }
      if (!granted) {
        if (_watchStartup) {
          _cancelRetry();
          _attempt?.finish(PlayOutcome.failed);
          _focusFailed = true;
          _attempt?.recordFailure('音频焦点被拒', _openReport);
          startupFailed.value = true;
        }
        PixelRuntime.playbackIssue = '焦点被拒绝';
        SmartDialog.showToast('暂时无法获得音频焦点');
        return;
      }
    }
    if (_focusFailed) {
      _focusFailed = false;
      startupFailed.value = false;
    }
    PixelRuntime.playbackStep = '已请求播放';
    if (_attempt?.initialized == true && _attempt?.feed == PlayFeed.following) {
      _followingStart = true;
    }
    _watchStart(player);
    await player.play();
    if (!current()) return;
    if (_appHidden || _playOwner != owner) {
      await pause();
      return;
    }
    playerStatus = PlayerStatus.playing;
  }

  // Already initialized media has no new first-frame event. Track the
  // confirmed start separately, without inventing a frame or restart sample.
  Future<void> playInitialized(PlayAttempt row, {bool earlyRenewal = false}) async {
    final serial = _sourceSerial;
    final owner = _playOwner;
    if (owner == null || _loadedSerial != serial || _appHidden || !visible ||
        _sourceValid?.call() == false) {
      row.finish(PlayOutcome.abandoned);
      return;
    }
    _attempt = row;
    // The route is attributed at the tap, after a paused pre-initialization.
    // Arm the probe here, never when the user is just reading the page.
    if (_watchStartup && row.feed == PlayFeed.following) {
      _earlyRenewal = earlyRenewal && dataSource.audioSource?.isNotEmpty == true;
    }
    try {
      await play();
      if (_sourceSerial != serial || owner != _playOwner || _appHidden || !visible) {
        row.finish(PlayOutcome.abandoned);
      } else if (!_watchStartup && _videoPlayerController?.state.playing == true) {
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
