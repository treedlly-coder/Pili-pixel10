import 'package:PiliPlus/utils/pixel_interaction.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/cropped_image.dart';
import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/disabled_icon.dart';
import 'package:PiliPlus/common/widgets/flutter/popup_menu.dart';
import 'package:PiliPlus/common/widgets/gesture/immediate_tap_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/gesture/mouse_interactive_viewer.dart';
import 'package:PiliPlus/common/widgets/gesture/player_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/loading_widget.dart';
import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/common/widgets/player_bar.dart';
import 'package:PiliPlus/common/widgets/progress_bar/audio_video_progress_bar.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart' as ugc;
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/post_panel/popup_menu_text.dart';
import 'package:PiliPlus/pages/video/post_panel/view.dart';
import 'package:PiliPlus/pages/video/widgets/header_control.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/bottom_control_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/double_tap_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_layout.dart';
import 'package:PiliPlus/plugin/pl_player/models/gesture_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/speed_lock_hint.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/app_bar_ani.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/backward_seek.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/bottom_control.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/common_btn.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/forward_seek.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/animated_webp.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/play_pause_btn.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/speed_lock_arrows.dart';
import 'package:PiliPlus/utils/cache_manager.dart';
import 'package:PiliPlus/common/widgets/pixel_motion.dart';
import 'package:flutter/material.dart' as sdk show AnimatedIcon, AnimatedIcons, CircularProgressIndicator, DialogRoute, Dialog;
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/pixel_layout.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/mobile_observer.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:collection/collection.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show SemanticsConfiguration;
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:PiliPlus/utils/pixel_volume.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:PiliPlus/plugin/pl_player/media3_player.dart' show SimpleVideo, SubtitleView;
import 'package:PiliPlus/utils/pixel_brightness.dart';

part 'widgets.dart';
part 'pixel_dock.dart';

class PLVideoPlayer extends StatefulWidget {
  const PLVideoPlayer({
    required this.maxWidth,
    required this.maxHeight,
    required this.plPlayerController,
    this.videoDetailController,
    this.introController,
    required this.headerControl,
    this.bottomControl,
    this.docked = false,
    this.showEpisodes,
    this.showViewPoints,
    this.fill = Colors.black,
    this.alignment = Alignment.center,
    super.key,
  });

  final double maxWidth;
  final double maxHeight;
  final PlPlayerController plPlayerController;
  final VideoDetailController? videoDetailController;
  final CommonIntroController? introController;
  final Widget headerControl;
  final Widget? bottomControl;
  final bool docked;
  final ugc.ShowEpisodes? showEpisodes;
  final VoidCallback? showViewPoints;
  final Color fill;
  final Alignment alignment;

  @override
  State<PLVideoPlayer> createState() => _PLVideoPlayerState();
}

class _PLVideoPlayerState extends State<PLVideoPlayer>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  late AnimationController _animationController;
  AnimationController? _resetZoom;
  void _dispatchVolume(double value) {
    if (!mounted) return;
    plPlayerController.systemVolume.value = value;
    plPlayerController.systemSilent.value = PixelVolume.shared.silent;
    if (!Pref.enableAppVolume) plPlayerController.volume.value = value;
  }

  late final CommonIntroController introController = widget.introController!;
  PgcIntroController get pgcController => introController as PgcIntroController;
  UgcIntroController get ugcController => introController as UgcIntroController;
  late final videoDetailController = widget.videoDetailController!;

  final _playerKey = GlobalKey();
  final _videoKey = GlobalKey();

  final RxDouble _brightnessValue = 0.0.obs;
  final RxBool _brightnessIndicator = false.obs;
  Timer? _brightnessTimer;
  bool _exportingClip = false;
  AnimatedWebp? _clipExport;

  late FullScreenMode mode;

  late final RxBool showRestoreScaleBtn = false.obs;

  GestureType? _gestureType;
  Offset? _initialFocalPoint;

  (PlayOwner, (int, int))? _backgroundResume;

  PixelBrightness? _dragLight;
  int _lightId = 0;

  StreamSubscription? _controlsListener;
  StreamSubscription? _layoutListener;
  void _onControlChanged(bool val) {
    final visible = val && !plPlayerController.controlsLock.value;
    if (!visible && PlatformUtils.isDesktop) {
      plPlayerController.hideDesktopProgressPreview();
    }

    if ((widget.headerControl.key as GlobalKey<TimeBatteryMixin>).currentState
        case final state?) {
      if (state.mounted) {
        state.provider
          ?..startIfNeeded()
          ..muted = !visible;
        if (visible) {
          state
            ..updateBatteryInfoIfNeeded()
            ..startClock();
        } else {
          state
            ..stopBatteryInfoListener()
            ..stopClock();
        }
      }
    }

    if (visible) {
      _animationController.forward();
    } else {
      _animationController.reverse();
    }

    if (widget.videoDetailController case final controller?) {
      if (visible && (controller.vttSubtitlesIndex.value > 0 ||
          controller.vttSecondarySubtitlesIndex.value > 0)) {
        _adjustSubPaddingIfNeeded();
      } else {
        _resetSubPaddingIfNeeded();
      }
    }
  }

  void _adjustSubPaddingIfNeeded() {
    const int minPadding = 70;
    if (plPlayerController.subtitlePaddingB < minPadding) {
      plPlayerController
        ..tmpSubtitlePaddingB = plPlayerController.subtitlePaddingB
        ..subtitlePaddingB = minPadding
        ..updateSubtitleStyle();
    }
  }

  void _resetSubPaddingIfNeeded() {
    if (plPlayerController.tmpSubtitlePaddingB != null) {
      plPlayerController
        ..subtitlePaddingB = plPlayerController.tmpSubtitlePaddingB!
        ..updateSubtitleStyle()
        ..tmpSubtitlePaddingB = null;
    }
  }

  @override
  void initState() {
    super.initState();
    addObserverMobile(this);

    _controlsListener = plPlayerController.showControls.listen(
      _onControlChanged,
    );
    _layoutListener = plPlayerController.fullscreenLayout.listen((_) {
      if (mounted) setState(() {});
    });

    _transformationController = TransformationController()
      ..addListener(_onTransformChanged);

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 100),
    );
    // 挂载前 showControls 可能已被置真（如页面 initState 先行
    // controls = true，播放器随 videoState 延后挂载）——Rx.listen 只收变更
    // 事件，不同步初值的话控制栏要等下一次 showControls 变更才会入场。
    // 延迟到首帧后执行，让 headerControl 的时间/电量状态也能被正确启动。
    if (plPlayerController.showControls.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && plPlayerController.showControls.value) {
          _onControlChanged(true);
        }
      });
    }

    if (PlatformUtils.isMobile) {
      PixelVolume.shared.attach(this, _dispatchVolume);
    }

    _tapGestureRecognizer = ImmediateTapGestureRecognizer(onTapUp: _onTapUp);

    _doubleTapGestureRecognizer = DoubleTapGestureRecognizer()
      ..onDoubleTapDown = _onDoubleTapDown
      ..onDoubleTap = _onDoubleTap
      ..onDoubleTapCancel = () => _pendingMouseDoubleTapFullScreen = null;

    _scaleGestureRecognizer = PlayerScaleGestureRecognizer(
      debugOwner: this,
      dragStartBehavior: .start,
      allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
      // 触控板滑动交给进度/音量回调；固定画面焦点，保留捏合缩放。
      trackpadScrollToScaleFactor: Offset.zero,
      trackpadScrollCausesScale: true,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (const <AppLifecycleState>[.hidden, .paused, .detached].contains(state)) {
      unawaited(_clipExport?.cancel());
      final owner = PlPlayerController.playOwner;
      if (owner == null || (widget.videoDetailController != null &&
          widget.videoDetailController!.heroTag != owner.tag)) {
        _backgroundResume = null;
        return;
      }
      if (plPlayerController.fetchingTracks.value) {
        _backgroundResume = null;
        plPlayerController.interruptStartupLookup();
        unawaited(plPlayerController.pause());
        return;
      }
      final player = plPlayerController.videoPlayerController;
      if (_backgroundResume == null && player?.state.playing == true) {
        unawaited(plPlayerController.pause());
        _backgroundResume = (owner, plPlayerController.resumeTicket);
      }
    } else if (state == AppLifecycleState.resumed) {
      final resume = _backgroundResume;
      _backgroundResume = null;
      if (resume == null) return;
      // Let every lifecycle observer update visibility first. A pause, page
      // transfer or source change during the interruption cancels the ticket.
      scheduleMicrotask(() {
        if (!mounted || resume.$1 != PlPlayerController.playOwner ||
            !plPlayerController.canResume(resume.$2) ||
            ModalRoute.of(context)?.isCurrent != true) return;
        unawaited(plPlayerController.play());
      });
    }
  }

  void _showBrightness(double value) {
    if (!mounted || _dragLight != PixelBrightness.current ||
        _dragLight?.generation != _lightId) return;
    _brightnessValue.value = value;
    _brightnessIndicator.value = true;
    _brightnessTimer?.cancel();
    _brightnessTimer = Timer(const Duration(milliseconds: 200), () {
      if (mounted) {
        _brightnessIndicator.value = false;
      }
    });
  }

  @override
  void dispose() {
    unawaited(_clipExport?.cancel());
    _pendingMouseDoubleTapFullScreen = null;
    _pendingTouchFullScreenToggle = null;
    _activeTouchPointers.clear();
    removeObserverMobile(this);
    _tapGestureRecognizer.dispose();
    _longPressRecognizer?.dispose();
    _doubleTapGestureRecognizer.dispose();
    _scaleGestureRecognizer.dispose();
    _dragLight = null;
    _resetSubPaddingIfNeeded();
    _controlsListener?.cancel();
    _layoutListener?.cancel();
    _brightnessTimer?.cancel();
    _resetZoom?.dispose();
    _animationController.dispose();
    _transformationController
      ..removeListener(_onTransformChanged)
      ..dispose();
    if (PlatformUtils.isMobile) PixelVolume.shared.detach(this);
    super.dispose();
  }

  // 动态构建底部控制条
  Widget buildBottomControl(
    VideoDetailController videoDetailController,
    bool isLandscape,
  ) {
    final videoDetail = introController.videoDetail.value;
    final isSeason = videoDetail.ugcSeason != null;
    final isPart = videoDetail.hasParts;
    final isPgc = !videoDetailController.isUgc;
    final isPlayAll = videoDetailController.isPlayAll;
    final anySeason = isSeason || isPart || isPgc || isPlayAll;
    final isFullScreen = this.isFullScreen;
    final double widgetWidth = isLandscape && isFullScreen ? 42 : 35;

    Widget progressWidget(
      BottomControlType bottomControl,
    ) => switch (bottomControl) {
      /// 播放暂停
      BottomControlType.playOrPause => PlayOrPauseButton(
        plPlayerController: plPlayerController,
      ),

      /// 上一集
      BottomControlType.pre => ComBtn(
        width: widgetWidth,
        height: 30,
        tooltip: '上一集',
        icon: const Icon(
          Icons.skip_previous,
          size: 22,
          color: Colors.white,
        ),
        onTap: () {
          if (!introController.prevPlay(manual: true)) {
            SmartDialog.showToast('已经是第一集了');
          }
        },
      ),

      /// 下一集
      BottomControlType.next => ComBtn(
        width: widgetWidth,
        height: 30,
        tooltip: '下一集',
        icon: const Icon(
          Icons.skip_next,
          size: 22,
          color: Colors.white,
        ),
        onTap: () {
          if (!introController.nextPlay(manual: true)) {
            SmartDialog.showToast('已经是最后一集了');
          }
        },
      ),

      /// 时间进度
      BottomControlType.time => Obx(
        () => _VideoTime(
          position: DurationUtils.formatDuration(
            plPlayerController.position.value,
          ),
          duration: DurationUtils.formatDuration(
            plPlayerController.duration.value,
          ),
        ),
      ),

      /// 高能进度条

      /// 分段信息
      BottomControlType.viewPoints => Obx(
        () {
          if (videoDetailController.viewPointList.isNotEmpty) {
            final viewPoints = videoDetailController.viewPointList;
            final positionSec = plPlayerController.position.value;
            // Find current segment
            String? currentTitle;
            for (final seg in viewPoints) {
              if (seg.from != null &&
                  seg.to != null &&
                  positionSec >= seg.from! &&
                  positionSec < seg.to!) {
                currentTitle = seg.title;
                break;
              }
            }
            if (currentTitle != null && currentTitle.isNotEmpty) {
              final maxW = isLandscape && isFullScreen ? 160.0 : 135.0;

              // Use TextPainter to manually truncate the string to ensure the Text widget
              // tight-wraps the text, avoiding the layout padding caused by TextOverflow.ellipsis
              const textStyle = TextStyle(
                color: Colors.white,
                fontSize: 12,
              );
              String displayTitle = currentTitle;
              // Padding(6x2) + gap(4) + chevron(~10) = 26
              final maxTextW = maxW - 26.0;

              final tp = TextPainter(
                text: TextSpan(text: displayTitle, style: textStyle),
                textDirection: ui.TextDirection.ltr,
                textScaler: MediaQuery.textScalerOf(context),
                maxLines: 1,
              )..layout(maxWidth: maxTextW);

              if (tp.didExceedMaxLines) {
                // '...' is roughly 14px wide
                final pos = tp.getPositionForOffset(Offset(maxTextW - 14.0, 0));
                if (pos.offset > 0 && pos.offset < displayTitle.length) {
                  displayTitle = '${displayTitle.substring(0, pos.offset)}...';
                }
              }

              tp.dispose();
              return GestureDetector(
                onTap: widget.showViewPoints,
                behavior: HitTestBehavior.opaque,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxW),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            displayTitle,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.fade,
                            style: textStyle,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Text(
                          '>',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }
            // Fallback: show icon if no segment matched
            return ComBtn(
              width: widgetWidth,
              height: 30,
              tooltip: '分段信息',
              icon: DisabledIcon(
                disable: !videoDetailController.showVP.value,
                child: const Icon(
                  CustomIcons.view_headline_rotate_90,
                  size: 22,
                  color: Colors.white,
                ),
              ),
              onTap: widget.showViewPoints,
            );
          }
          return const SizedBox.shrink();
        },
      ),

      /// 选集
      BottomControlType.episode => ComBtn(
        width: widgetWidth,
        height: 30,
        tooltip: '选集',
        icon: const Icon(
          Icons.list,
          size: 22,
          color: Colors.white,
        ),
        onTap: () {
          // part -> playAll -> season(pgc)
          if (isPlayAll && !isPart) {
            widget.showEpisodes?.call(type: null);
            return;
          }
          widget.showEpisodes?.call(
            type: isSeason
                ? .season
                : isPgc
                ? .pgc
                : .part,
          );
        },
      ),

      /// 画面比例
      BottomControlType.fit => Obx(
        () {
          final fit = plPlayerController.videoFit.value;
          return StaticPopupMenuButton<VideoFitType>(
            tooltip: '画面比例',
            requestFocus: false,
            initialValue: fit,
            color: const Color(0xFF202830),
            menuPadding: EdgeInsets.zero,
            menuItemOuterPadding: EdgeInsets.zero,
            menuItemStateLayerColor: Colors.white,
            itemBuilder: (context) {
              return VideoFitType.values
                  .map(
                    (boxFit) => PopupMenuItem<VideoFitType>(
                      height: 44,
                      padding: const EdgeInsets.only(left: 30),
                      value: boxFit,
                      onTap: () => plPlayerController.toggleVideoFit(boxFit),
                      child: Text(
                        boxFit.desc,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  )
                  .toList();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                fit.desc,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          );
        },
      ),

      BottomControlType.aiTranslate => Obx(
        () {
          final list = videoDetailController.languages.value;
          if (list != null && list.isNotEmpty) {
            return StaticPopupMenuButton<String>(
              tooltip: '翻译',
              requestFocus: false,
              initialValue: videoDetailController.currLang.value,
              onSelected: videoDetailController.setLanguage,
              color: const Color(0xFF202830),
              menuPadding: EdgeInsets.zero,
              menuItemOuterPadding: EdgeInsets.zero,
              menuItemStateLayerColor: Colors.white,
              itemBuilder: (context) => [
                const PopupMenuItem<String>(
                  height: 44,
                  value: '',
                  child: Text(
                    "关闭翻译",
                    style: TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
                ...list.map(
                  (e) => PopupMenuItem<String>(
                    height: 44,
                    value: e.lang,
                    child: Text(
                      e.title!,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                ),
              ],
              child: SizedBox(
                width: widgetWidth,
                height: 30,
                child: const Icon(
                  Icons.translate,
                  size: 18,
                  color: Colors.white,
                ),
              ),
            );
          }
          return const SizedBox.shrink();
        },
      ),

      /// 字幕
      BottomControlType.subtitle => Obx(
        () {
          if (videoDetailController.subtitles.isNotEmpty) {
            final val = videoDetailController.vttSubtitlesIndex.value;
            return StaticPopupMenuButton<int>(
              tooltip: '字幕',
              requestFocus: false,
              initialValue: val,
              color: const Color(0xFF202830),
              menuPadding: EdgeInsets.zero,
              menuItemOuterPadding: EdgeInsets.zero,
              menuItemStateLayerColor: Colors.white,
              itemBuilder: (context) {
                // 只有一条字幕时退回旧版单列菜单
                // 两条以上才用主/副双栏面板
                if (videoDetailController.subtitles.length < 2) {
                  return [
                    PopupMenuItem<int>(
                      value: 0,
                      height: 44,
                      onTap: () => videoDetailController.setSubtitle(0),
                      child: const Text(
                        "关闭字幕",
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    ...videoDetailController.subtitles.mapIndexed((i, e) {
                      return PopupMenuItem<int>(
                        value: i + 1,
                        height: 44,
                        onTap: () => videoDetailController.setSubtitle(i + 1),
                        child: Text(
                          e.lanDoc ?? e.lan,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const .new(color: Colors.white, fontSize: 13),
                        ),
                      );
                    }),
                  ];
                }
                return [
                  // 主/副字幕双栏选择面板,点击不关闭菜单,可连续设置
                  PopupMenuItem<int>(
                    enabled: false,
                    padding: EdgeInsets.zero,
                    child: _SubtitleSelectPanel(
                      controller: videoDetailController,
                    ),
                  ),
                ];
              },
              child: SizedBox(
                width: widgetWidth,
                height: 30,
                child: val <= 0 && videoDetailController.vttSecondarySubtitlesIndex.value <= 0
                    ? const Icon(
                        Icons.closed_caption_off_outlined,
                        size: 22,
                        color: Colors.white,
                      )
                    : const Icon(
                        Icons.closed_caption_off_rounded,
                        size: 22,
                        color: Colors.white,
                      ),
              ),
            );
          }
          return const SizedBox.shrink();
        },
      ),

      /// 播放速度
      BottomControlType.speed => Obx(
        () => StaticPopupMenuButton<double>(
          tooltip: '倍速',
          requestFocus: false,
          initialValue: plPlayerController.playbackSpeed,
          color: const Color(0xFF202830),
          menuPadding: EdgeInsets.zero,
          menuItemOuterPadding: EdgeInsets.zero,
          menuItemStateLayerColor: Colors.white,
          itemBuilder: (context) {
            return plPlayerController.speedList
                .map(
                  (double speed) => PopupMenuItem<double>(
                    height: 44,
                    padding: const EdgeInsets.only(left: 30),
                    value: speed,
                    onTap: () =>
                        plPlayerController.setManualPlaybackSpeed(speed),
                    child: Text(
                      "${speed}X",
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      semanticsLabel: "$speed倍速",
                    ),
                  ),
                )
                .toList();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              "${plPlayerController.playbackSpeed}X",
              style: const TextStyle(color: Colors.white, fontSize: 13),
              semanticsLabel: "${plPlayerController.playbackSpeed}倍速",
            ),
          ),
        ),
      ),

      BottomControlType.qa => Obx(
        () {
          final VideoQuality? currentVideoQa =
              videoDetailController.currentVideoQa.value;
          if (currentVideoQa == null) {
            return const SizedBox.shrink();
          }
          final PlayUrlModel videoInfo = videoDetailController.data;
          if (videoInfo.dash == null) {
            return const SizedBox.shrink();
          }
          final videoFormat = videoInfo.supportFormats!;
          final availableQa = videoInfo.dash!.video!.availableVideoQualities;
          return StaticPopupMenuButton<int>(
            tooltip: '画质',
            requestFocus: false,
            initialValue: currentVideoQa.code,
            color: const Color(0xFF202830),
            menuPadding: EdgeInsets.zero,
            menuItemOuterPadding: EdgeInsets.zero,
            menuItemStateLayerColor: Colors.white,
            itemBuilder: (context) {
              return List.generate(
                videoFormat.length,
                (index) {
                  final item = videoFormat[index];
                  final enabled = availableQa.contains(item.quality);
                  return PopupMenuItem<int>(
                    enabled: enabled,
                    height: 44,
                    padding: const EdgeInsets.only(left: 15, right: 10),
                    value: item.quality,
                    onTap: () {
                      if (currentVideoQa.code == item.quality) {
                        return;
                      }
                      final int quality = item.quality!;
                      pixelTouch(PixelTouch.tick);
                      final newQa = VideoQuality.fromCode(quality);
                      videoDetailController
                        ..plPlayerController.cacheVideoQa = newQa.code
                        ..currentVideoQa.value = newQa
                        ..updatePlayer();

                      SmartDialog.showToast("画质已变为：${newQa.desc}");

                      // update
                      videoDetailController.persistVideoQa(quality);
                    },
                    child: Text(
                      item.newDesc ?? item.quality.toString(),
                      style: enabled
                          ? const TextStyle(color: Colors.white, fontSize: 13)
                          : const TextStyle(
                              color: Color(0x62FFFFFF),
                              fontSize: 13,
                            ),
                    ),
                  );
                },
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                currentVideoQa.shortDesc,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          );
        },
      ),

      /// 全屏
      BottomControlType.fullscreen => ComBtn(
        width: widgetWidth,
        height: 30,
        tooltip: isFullScreen ? '退出全屏' : '全屏',
        icon: isFullScreen
            ? const Icon(Icons.fullscreen_exit, size: 24, color: Colors.white)
            : const Icon(Icons.fullscreen, size: 24, color: Colors.white),
        onTap: () =>
            plPlayerController.triggerFullScreen(status: !isFullScreen),
        onSecondaryTap: () => plPlayerController.triggerFullScreen(
          status: !isFullScreen,
          inAppFullScreen: true,
        ),
      ),
    };

    if (widget.docked && !isFullScreen) {
      // Secondary tools stay on a tap. Never duplicate the portrait transport.
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (plPlayerController.showViewPoints) progressWidget(.viewPoints),
            if (anySeason) progressWidget(.episode),
            progressWidget(.subtitle),
          ],
        ),
      );
    }
    final compact = !isFullScreen && maxWidth < 500;
    List<BottomControlType> userSpecifyItemLeft = [
      .playOrPause,
      .time,
      if (anySeason && !compact) ...[.pre, .next],
    ];

    final flag =
        isFullScreen || maxWidth >= 500;
    List<BottomControlType> userSpecifyItemRight = [
      if (plPlayerController.showViewPoints) .viewPoints,
      if (anySeason) .episode,
      if (flag) .fit,
      if (!compact) .aiTranslate,
      .subtitle,
      .speed,
      if (flag) .qa,
      .fullscreen,
    ];
    if (plPlayerController.usesFullscreenLayout) {
      final layout = plPlayerController.fullscreenLayout.value;
      final available = userSpecifyItemRight.toSet();
      userSpecifyItemRight = [
        for (final item in layout.items(PlayerLayoutRegion.bottom))
          if (layout.shows(item))
            if (BottomControlType.values.byName(item.name) case final control)
              if (available.contains(control)) control,
        .fullscreen,
      ];
    }
    return PlayerBar(
      left: Row(
        mainAxisSize: .min,
        children: userSpecifyItemLeft.map(progressWidget).toList(),
      ),
      right: Row(
        mainAxisSize: .min,
        children: userSpecifyItemRight.map(progressWidget).toList(),
      ),
    );
  }

  PlPlayerController get plPlayerController => widget.plPlayerController;

  bool get isFullScreen => plPlayerController.isFullScreen.value;

  late final TransformationController _transformationController;

  late ColorScheme colorScheme;
  late double maxWidth;
  late double maxHeight;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    colorScheme = ColorScheme.of(context);
    // 首次计算遮挡区的地方（dpr 到这里才可读）
  }


  bool _systemBackEdge = false;

  void _onPanStart(ScaleStartDetails details) {
    _dragLight = ModalRoute.of(context)?.isCurrent == true ? PixelBrightness.current : null;
    _lightId = _dragLight?.generation ?? 0;
    _systemBackEdge = false;
    if (Platform.isAndroid && Pref.enablePredictiveBack) {
      final media = MediaQuery.of(context);
      final edge = media.systemGestureInsets;
      final x = details.focalPoint.dx;
      _systemBackEdge = inSystemBackArea(x, media.size.width, edge.left, edge.right);
    }
    _isDesktopTouchPan =
        PlatformUtils.isDesktop && details.kind == ui.PointerDeviceKind.touch;
    _pendingTouchFullScreenToggle = null;
    _gestureType = null;
    _initialFocalPoint = details.localFocalPoint;
  }

  // 显隐由 _onTransformChanged 统一驱动
  void _onScaleUpdate(double scale) {}

  // 浮点残差，不与 identity 精确比较
  void _onTransformChanged() {
    final matrix = _transformationController.value;
    final translation = matrix.getTranslation();
    showRestoreScaleBtn.value =
        translation.x.abs() > 0.5 ||
        translation.y.abs() > 0.5 ||
        matrix.storage[1].abs() > 1e-3 ||
        (matrix.getMaxScaleOnAxis() - 1).abs() > 1e-3;
  }

  void _onHorizontalDragStart() {
    plPlayerController.onSeekStart(plPlayerController.position.value);
  }

  void _onHorizontalDragUpdate(double dx) {
    final curPos =
        plPlayerController.seekToPos?.inMilliseconds ??
        plPlayerController.seekPosition.value * 1000;
    final posDelta = (plPlayerController.sliderScale * dx / maxWidth).round();
    final newPos = (curPos + posDelta).clamp(
      0,
      plPlayerController.durationInMilliseconds,
    );
    final seconds = newPos ~/ 1000;
    plPlayerController
      ..seekToPos = Duration(milliseconds: newPos)
      ..updateSeekPosition(seconds);
    if (plPlayerController.showSeekPreview) {
      plPlayerController.updatePreviewIndex(seconds);
    }
  }

  void _onHorizontalDragEnd() {
    if (plPlayerController.seekToPos case final seekToPos?) {
      feedBack();
      plPlayerController
        ..position.value = seekToPos.inSeconds
        ..seekTo(seekToPos)
        ..seekToPos = null;
    } else {
      plPlayerController.position.value =
          plPlayerController.videoPlayerController?.state.position.inSeconds ??
          0;
    }
    plPlayerController.onSeekEnd();
  }

  void _onPanUpdate(ScaleUpdateDetails details) {
    if (_systemBackEdge) return;
    if (_gestureType == null) {
      final cumulativeDelta = details.localFocalPoint - _initialFocalPoint!;
      if (cumulativeDelta.distanceSquared < 1) return;
      final dx = cumulativeDelta.dx.abs();
      final dy = cumulativeDelta.dy.abs();
      if (dx > 3 * dy) {
        _onHorizontalDragStart();
        _gestureType = .horizontal;
      } else if (dy > 3 * dx) {
        if (!plPlayerController.enableSlideVolumeBrightness &&
            !plPlayerController.enableSlideFS) {
          return;
        }

        final double tapPosition = details.localFocalPoint.dx;
        final double sectionWidth = maxWidth / 3;
        if (tapPosition < sectionWidth) {
          if (!plPlayerController.enableSlideVolumeBrightness) {
            return;
          }
          // 左边区域
          if (PlatformUtils.isDesktop) {
            _gestureType = .right;
          } else {
            _gestureType = .left;
          }
        } else if (tapPosition < sectionWidth * 2) {
          if (!plPlayerController.enableSlideFS) {
            return;
          }
          // 全屏
          _gestureType = .center;
        } else {
          if (!plPlayerController.enableSlideVolumeBrightness) {
            return;
          }
          // 右边区域
          plPlayerController.startVolumeTouch();
          _gestureType = .right;
        }
      }
      return;
    }

    Offset delta = details.focalPointDelta;

    if (_gestureType == .horizontal) {
      // live模式下禁用
      if (plPlayerController.isLive) return;

      final height = maxHeight * 0.125;
      if (details.localFocalPoint.dy <= height &&
          (details.localFocalPoint.dx >= maxWidth * 0.875 ||
              details.localFocalPoint.dx <= maxWidth * 0.125)) {
        if (!plPlayerController.hasToasted) {
          plPlayerController
            ..seekToPos = null
            ..hasToasted = true
            ..hidePreviewIfNeeded();
          SmartDialog.showAttach(
            targetContext: context,
            alignment: .center,
            usePenetrate: true,
            animationType: .fade,
            maskColor: Colors.transparent,
            displayTime: const Duration(milliseconds: 1500),
            animationTime: const Duration(milliseconds: 200),
            builder: (context) => Container(
              padding: const .symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: const .all(.circular(6)),
                color: colorScheme.secondaryContainer,
              ),
              child: Text(
                '松开手指，取消进退',
                style: TextStyle(color: colorScheme.onSecondaryContainer),
              ),
            ),
          );
        }
        return;
      } else if (plPlayerController.hasToasted) {
        plPlayerController.hasToasted = false;
      }

      _onHorizontalDragUpdate(delta.dx);
    } else if (_gestureType == .left) {
      // 左边区域 👈
      if (maxHeight > 0) {
        _dragLight?.drag(_lightId, -delta.dy / (maxHeight * 3), _showBrightness);
      }
    } else if (_gestureType == .center) {
      // 全屏
      const double threshold = 2.5; // 滑动阈值
      double cumulativeDy = details.localFocalPoint.dy - _initialFocalPoint!.dy;

      void fullScreenTrigger(bool status) {
        if (_isDesktopTouchPan) {
          if (_activeTouchPointers.length == 1) {
            _pendingTouchFullScreenToggle = (
              pointer: _activeTouchPointers.single,
              target: status,
              wasFullScreen: isFullScreen,
            );
          }
        } else {
          plPlayerController.triggerFullScreen(status: status);
        }
      }

      if (cumulativeDy > threshold) {
        _gestureType = .center_down;
        if (isFullScreen ^ plPlayerController.fullScreenGestureReverse) {
          fullScreenTrigger(
            plPlayerController.fullScreenGestureReverse,
          );
        }
      } else if (cumulativeDy < -threshold) {
        _gestureType = .center_up;
        if (!isFullScreen ^ plPlayerController.fullScreenGestureReverse) {
          fullScreenTrigger(
            !plPlayerController.fullScreenGestureReverse,
          );
        }
      }
    } else if (_gestureType == .right) {
      // 右边区域
      EasyThrottle.throttle(
        'setVolume',
        const Duration(milliseconds: 20),
        () {
          final double volumeRaw =
              plPlayerController.volume.value - delta.dy / (maxHeight * 0.5);
          final double volume = clampDouble(
            volumeRaw,
            0.0,
            plPlayerController.gestureVolumeMax,
          );
          // 音量增强：触达 1.0 时提示再次滑动才能突破
          if (volumeRaw > 1.0 &&
              !plPlayerController.volumeBoostUnlocked &&
              Pref.enableAppVolume &&
              Pref.enableVolumeBoost) {
            SmartDialog.showToast('再次滑动以突破 100%');
          }
          plPlayerController.setVolume(volume);
        },
      );
    }
  }

  void _onPanEnd(ScaleEndDetails details) {
    if (_gestureType == .right) plPlayerController.finishVolumeTouch();
    if (details.pointerCount != 0) {
      _pendingTouchFullScreenToggle = null;
    }
    _isDesktopTouchPan = false;
    if (_gestureType == .horizontal) {
      _onHorizontalDragEnd();
    }
    _initialFocalPoint = null;
    // 松手后：若音量已在 1.0，解锁下次可突破；否则重置
    if (plPlayerController.volume.value >= 1.0) {
      plPlayerController.volumeBoostUnlocked = true;
    } else {
      plPlayerController.onVolumeGestureEnd();
    }
    _gestureType = null;
  }

  void onDoubleTapDownMobile(TapDownDetails details) {
    if (plPlayerController.isLive || plPlayerController.controlsLock.value) {
      return;
    }
    final double tapPosition = details.localPosition.dx;
    final double sectionWidth = maxWidth / 4;
    DoubleTapType type;
    if (tapPosition < sectionWidth) {
      type = DoubleTapType.left;
    } else if (tapPosition < sectionWidth * 3) {
      type = DoubleTapType.center;
    } else {
      type = DoubleTapType.right;
    }
    plPlayerController.doubleTapFuc(type);
  }

  void _onTapUp(TapUpDetails details) {
    switch (details.kind) {
      case ui.PointerDeviceKind.mouse when PlatformUtils.isDesktop:
        plPlayerController.onDoubleTapCenter();
      default:
        plPlayerController.controls = !plPlayerController.showControls.value;
    }
  }

  bool? _pendingMouseDoubleTapFullScreen;

  void _onDoubleTapDown(TapDownDetails details) {
    _pendingMouseDoubleTapFullScreen = null;
    switch (details.kind) {
      case ui.PointerDeviceKind.mouse when PlatformUtils.isDesktop:
        if (Platform.isMacOS) {
          _pendingMouseDoubleTapFullScreen = !isFullScreen;
        } else {
          plPlayerController.triggerFullScreen(status: !isFullScreen);
        }
      default:
        onDoubleTapDownMobile(details);
    }
  }

  void _onDoubleTap() {
    final target = _pendingMouseDoubleTapFullScreen;
    _pendingMouseDoubleTapFullScreen = null;
    if (target == null) return;

    // macOS 全屏过渡可能丢失鼠标 Up，等双击确认及本次指针路由结束后再切换。
    scheduleMicrotask(() {
      if (mounted &&
          !plPlayerController.controlsLock.value &&
          isFullScreen != target) {
        plPlayerController.triggerFullScreen(status: target);
      }
    });
  }

  /// 淡出动画期间冻结的锁定提示内容（图标 + 文案）
  (Widget?, String) _speedLockToastContent = (null, '');

  LongPressGestureRecognizer? _longPressRecognizer;
  LongPressGestureRecognizer get longPressRecognizer =>
      _longPressRecognizer ??= LongPressGestureRecognizer()
        ..onLongPressStart = ((_) =>
            plPlayerController.setLongPressStatus(true))
        ..onLongPressMoveUpdate = ((details) => plPlayerController
            .onLongPressMove(details.offsetFromOrigin.dy, maxHeight))
        ..onLongPressEnd = ((_) => plPlayerController.setLongPressStatus(false))
        ..onLongPressCancel = (() =>
            plPlayerController.setLongPressStatus(false, isCancel: true));
  late final ImmediateTapGestureRecognizer _tapGestureRecognizer;
  late final DoubleTapGestureRecognizer _doubleTapGestureRecognizer;
  late final PlayerScaleGestureRecognizer _scaleGestureRecognizer;

  static const _kOffsetThreshold = 25.0;
  bool _isPositionAllowed(Offset offset) {
    if (offset.dx < _kOffsetThreshold ||
        offset.dy < _kOffsetThreshold ||
        offset.dx > maxWidth - _kOffsetThreshold ||
        offset.dy > maxHeight - _kOffsetThreshold) {
      return false;
    }
    return true;
  }

  /// 鼠标中键/右键全屏切换的挂起项：(进入全屏, 应用内全屏)。
  /// 在鼠标按下时启动原生全屏过渡会与本次点击重叠，窗口可能卡在半过渡状态
  /// 导致鼠标事件失效，因此延后到抬起后执行。
  (bool, bool)? _pendingFullScreenToggle;

  final Set<int> _activeTouchPointers = {};
  bool _isDesktopTouchPan = false;
  ({int pointer, bool target, bool wasFullScreen})?
  _pendingTouchFullScreenToggle;

  void _onPointerDown(PointerDownEvent event) {
    // Check the original contact, before the recognizer applies touch slop.
    if (Platform.isAndroid && Pref.enablePredictiveBack &&
        event.kind == ui.PointerDeviceKind.touch) {
      final media = MediaQuery.of(context);
      final edge = media.systemGestureInsets;
      if (inSystemBackArea(event.position.dx, media.size.width, edge.left, edge.right)) {
        return;
      }
    }
    if (PlatformUtils.isDesktop && event.kind == ui.PointerDeviceKind.touch) {
      _pendingTouchFullScreenToggle = null;
      _activeTouchPointers.add(event.pointer);
    }
    if (PlatformUtils.isDesktop) {
      final buttons = event.buttons;
      final isSecondaryBtn = buttons == kSecondaryMouseButton;
      if (isSecondaryBtn || buttons == kMiddleMouseButton) {
        _pendingFullScreenToggle = (!isFullScreen, isSecondaryBtn);
        return;
      }
    }

    final controlsUnlock = !plPlayerController.controlsLock.value;
    if (PlatformUtils.isMobile) {
      _tapGestureRecognizer.addPointer(event);
      if (controlsUnlock) {
        if (!plPlayerController.isLive) {
          _doubleTapGestureRecognizer.addPointer(event);
          longPressRecognizer.addPointer(event);
        }
        _scaleGestureRecognizer
          ..isPosAllowed = _isPositionAllowed(event.localPosition)
          ..addPointer(event);
      }
    } else if (controlsUnlock) {
      if (plPlayerController.isLive) {
        _doubleTapGestureRecognizer.addPointer(event);
      } else {
        _tapGestureRecognizer.addPointer(event);
        _doubleTapGestureRecognizer.addPointer(event);
        longPressRecognizer.addPointer(event);
      }
      _scaleGestureRecognizer.addPointer(event);
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    _activeTouchPointers.remove(event.pointer);
    final touchPending = _pendingTouchFullScreenToggle;
    if (touchPending != null && touchPending.pointer == event.pointer) {
      // Listener 先于识别器收到 Up，等其清除触点后再改变原生窗口。
      scheduleMicrotask(() {
        if (!mounted || _pendingTouchFullScreenToggle != touchPending) return;
        _pendingTouchFullScreenToggle = null;
        if (_activeTouchPointers.isEmpty &&
            !plPlayerController.controlsLock.value &&
            isFullScreen == touchPending.wasFullScreen) {
          plPlayerController.triggerFullScreen(status: touchPending.target);
        }
      });
    }
    final pending = _pendingFullScreenToggle;
    if (pending == null || event.buttons != 0) {
      return;
    }
    _pendingFullScreenToggle = null;
    if (isFullScreen && plPlayerController.controlsLock.value) {
      plPlayerController
        ..controlsLock.value = false
        ..showControls.value = false;
    }
    plPlayerController.triggerFullScreen(
      status: pending.$1,
      inAppFullScreen: pending.$2,
    );
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (_gestureType == .right) plPlayerController.finishVolumeTouch();
    _activeTouchPointers.remove(event.pointer);
    _pendingTouchFullScreenToggle = null;
    _pendingFullScreenToggle = null;
  }

  void _onPointerPanZoomUpdate(PointerPanZoomUpdateEvent event) {
    if (plPlayerController.controlsLock.value) return;
    if (_gestureType == null) {
      final pan = event.pan;
      if (pan.distanceSquared < 1) return;
      final dx = pan.dx.abs();
      final dy = pan.dy.abs();
      if (dx > 3 * dy) {
        _onHorizontalDragStart();
        _gestureType = .horizontal;
      } else if (dy > 3 * dx) {
        plPlayerController.startVolumeTouch();
        _gestureType = .right;
      }
      return;
    }

    if (_gestureType == .horizontal) {
      if (plPlayerController.isLive) return;

      _onHorizontalDragUpdate(event.localPanDelta.dx);
    } else if (_gestureType == .right) {
      if (!plPlayerController.enableSlideVolumeBrightness) {
        return;
      }

      EasyThrottle.throttle(
        'setVolume',
        const Duration(milliseconds: 20),
        () {
          final double volumeRaw =
              plPlayerController.volume.value -
              event.localPanDelta.dy / (maxHeight * 0.5);
          final double volume = clampDouble(
            volumeRaw,
            0.0,
            plPlayerController.gestureVolumeMax,
          );
          // 音量增强：触达 1.0 时提示再次滑动才能突破
          if (volumeRaw > 1.0 &&
              !plPlayerController.volumeBoostUnlocked &&
              Pref.enableAppVolume &&
              Pref.enableVolumeBoost) {
            SmartDialog.showToast('再次滑动以突破 100%');
          }
          plPlayerController.setVolume(volume);
        },
      );
    }
  }

  void _onPointerPanZoomEnd(PointerPanZoomEndEvent event) {
    if (_gestureType == .right) plPlayerController.finishVolumeTouch();
    if (_gestureType == .horizontal) {
      _onHorizontalDragEnd();
    }
    // 松手后：若音量已在 1.0，解锁下次可突破；否则重置
    if (plPlayerController.volume.value >= 1.0) {
      plPlayerController.volumeBoostUnlocked = true;
    } else {
      plPlayerController.onVolumeGestureEnd();
    }
    _gestureType = null;
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      final offset = -event.scrollDelta.dy / 4000;
      final volume = clampDouble(
        plPlayerController.volume.value + offset,
        0.0,
        plPlayerController.maxVolume,
      );
      plPlayerController.setVolume(volume);
    }
  }

  Widget _buildLockBtn() {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Color(0xFF282A2D),
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
      child: Obx(() {
        final controlsLock = plPlayerController.controlsLock.value;
        return ComBtn(
          tooltip: controlsLock ? '解锁' : '锁定',
          icon: controlsLock
              ? const Icon(
                  Icons.lock_rounded,
                  size: 18,
                  color: Colors.white,
                )
              : const Icon(
                  Icons.lock_open_rounded,
                  size: 18,
                  color: Colors.white,
                ),
          onTap: () => plPlayerController.onLockControl(!controlsLock),
        );
      }),
    );
  }

  Widget _buildScreenshotBtn() {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Color(0xFF282A2D),
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
      child: ComBtn(
        tooltip: '截图',
        icon: const Icon(
          Icons.photo_camera,
          size: 20,
          color: Colors.white,
        ),
        onLongPress:
            (Platform.isAndroid || kDebugMode) && !plPlayerController.isLive
            ? _screenshotWebp
            : null,
        onTap: plPlayerController.takeScreenshot,
      ),
    );
  }

  Widget _buildLayoutSide(PlayerLayoutRegion region) {
    final isLeft = region == PlayerLayoutRegion.left;
    return ViewSafeArea(
      left: isLeft && !plPlayerController.removeSafeArea,
      right: !isLeft && !plPlayerController.removeSafeArea,
      child: Align(
        alignment: isLeft ? Alignment.centerLeft : Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 34),
          child: Obx(() {
            final layout = plPlayerController.fullscreenLayout.value;
            final locked = plPlayerController.controlsLock.value;
            final items = layout
                .items(region)
                .where(
                  (item) => layout.shows(item) || (item == .lock && locked),
                );
            return Offstage(
              offstage: !plPlayerController.showControls.value,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 20,
                children: [
                  for (final item in items)
                    item == .lock ? _buildLockBtn() : _buildScreenshotBtn(),
                ],
              ),
            );
          }),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    maxWidth = widget.maxWidth;
    maxHeight = widget.maxHeight;
    final isFullScreen = this.isFullScreen;
    final primary = isFullScreen && colorScheme.isLight
        ? colorScheme.inversePrimary
        : colorScheme.primary;
    late final thumbGlowColor = primary.withAlpha(80);
    late final bufferedBarColor = primary.withValues(alpha: 0.4);
    const TextStyle textStyle = TextStyle(
      color: Colors.white,
      fontSize: 12,
    );
    final isLive = plPlayerController.isLive;
    final surface = plPlayerController.videoController;
    // 锁定按钮显示在右侧：与截图按钮同组垂直居中
    final lockBtnOnRight =
        plPlayerController.showFsLockBtnRight &&
        plPlayerController.showFsLockBtn;

    final child = Stack(
      fit: StackFit.passthrough,
      key: _playerKey,
      children: <Widget>[
        _videoWidget,

        if (!isLive && surface != null)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !plPlayerController.enableDragSubtitle,
              child: Obx(
                () => SubtitleView(
                  controller: surface,
                  configuration: plPlayerController.subtitleConfig.value,
                  enableDragSubtitle: plPlayerController.enableDragSubtitle,
                  onUpdatePadding: plPlayerController.onUpdatePadding,
                ),
              ),
            ),
          ),

        /// 长按倍速 toast
        if (!isLive)
          IgnorePointer(
            ignoring: true,
            child: Align(
              alignment: Alignment.topCenter,
              child: FractionalTranslation(
                translation: isFullScreen
                    ? const Offset(0.0, 1.2)
                    : const Offset(0.0, 0.8),
                child: Obx(
                  () {
                    final hint = plPlayerController.speedLockHint.value;
                    // 内容只在提示可见时计算并缓存；淡出期间直接复用成品，
                    // 避免恢复速度时文案里的数字被实时刷新
                    if (!hint.isNone) {
                      final speedText =
                          '${plPlayerController.playbackSpeed}x播放';
                      _speedLockToastContent = switch (hint) {
                        SpeedLockHint.swipeUpToLock => (
                          const SpeedLockArrows(),
                          '上滑锁定$speedText',
                        ),
                        SpeedLockHint.releaseToLock => (
                          const Icon(
                            Icons.lock_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                          '松手锁定$speedText',
                        ),
                        SpeedLockHint.lockedConfirm => (
                          null,
                          '已经锁定$speedText',
                        ),
                        SpeedLockHint.swipeDownToUnlock => (
                          const SpeedLockArrows(down: true),
                          '下滑退出$speedText',
                        ),
                        SpeedLockHint.releaseToUnlock => (
                          const Icon(
                            Icons.lock_open_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                          '松手退出$speedText',
                        ),
                        SpeedLockHint.unlockedConfirm => (
                          null,
                          '已经恢复$speedText',
                        ),
                        SpeedLockHint.none => (null, ''),
                      };
                    }
                    final (icon, text) = _speedLockToastContent;
                    return AnimatedOpacity(
                      curve: Curves.easeInOut,
                      opacity: hint.isNone ? 0.0 : 1.0,
                      duration: pixelDuration(context, PixelMotion.exit),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: const BoxDecoration(
                          color: Color(0xFF282A2D),
                          borderRadius: BorderRadius.all(Radius.circular(16)),
                        ),
                        // 定高内容行：各状态胶囊等高，位置不随内容跳变
                        child: SizedBox(
                          height: 22,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 6,
                            children: [
                              if (icon != null)
                                TickerMode(enabled: !hint.isNone, child: icon),
                              Text(
                                text,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),

        /// 时间进度 toast
        if (!isLive)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: true,
              child: Obx(
                () {
                  final desktopPreview =
                      PlatformUtils.isDesktop &&
                      plPlayerController.showDesktopProgressFeedback.value;
                  final opacity =
                      desktopPreview ||
                          (!PlatformUtils.isDesktop &&
                              plPlayerController.isSeeking.value)
                      ? 1.0
                      : 0.0;
                  final displayPosition = desktopPreview
                      ? plPlayerController.progressPreviewSeconds.value
                      : plPlayerController.position.value;
                  Widget child = AnimatedOpacity(
                    curve: Curves.easeInOut,
                    opacity: opacity,
                    duration: pixelDuration(context, PixelMotion.exit),
                    child: Container(
                      decoration: const BoxDecoration(
                        color: Color(0xFF282A2D),
                        borderRadius: BorderRadius.all(Radius.circular(64)),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        spacing: 2,
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Obx(
                            () => Text(
                              DurationUtils.formatDuration(
                                plPlayerController.isSeeking.value
                                    ? plPlayerController.seekPosition.value
                                    : displayPosition,
                              ),
                              style: textStyle,
                            ),
                          ),
                          const Text('/', style: textStyle),
                          Text(
                            DurationUtils.formatDuration(
                              plPlayerController.duration.value,
                            ),
                            style: textStyle,
                          ),
                        ],
                      ),
                    ),
                  );

                  final previewValue =
                      plPlayerController.desktopProgressPreviewValue.value;
                  if (desktopPreview && previewValue != null) {
                    return _DesktopProgressPreviewLayout(
                      maxWidth: maxWidth,
                      previewValue: previewValue,
                      anchorWidth: desktopSeekPreviewWidth(
                        plPlayerController,
                        maxHeight,
                      ),
                      bottom: desktopProgressTimeIndicatorBottom,
                      child: child,
                    );
                  }

                  return Align(
                    alignment: Alignment.topCenter,
                    child: FractionalTranslation(
                      translation: isFullScreen
                          ? const Offset(0.0, 1.2)
                          : const Offset(0.0, 0.8),
                      child: child,
                    ),
                  );
                },
              ),
            ),
          ),

        /// 音量🔊 控制条展示
        IgnorePointer(
          ignoring: true,
          child: Align(
            alignment: Alignment.center,
            child: Obx(
              () {
                final volume = plPlayerController.volume.value;
                return AnimatedOpacity(
                  curve: Curves.easeInOut,
                  opacity: plPlayerController.volumeIndicator.value ? 1.0 : 0.0,
                  duration: pixelDuration(context, PixelMotion.exit),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: const BoxDecoration(
                      color: Color(0xFF282A2D),
                      borderRadius: BorderRadius.all(Radius.circular(64)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Icon(
                          volume == 0.0
                              ? Icons.volume_off
                              : volume < 0.5
                              ? Icons.volume_down
                              : Icons.volume_up,
                          color: Colors.white,
                          size: 20.0,
                        ),
                        const SizedBox(width: 2.0),
                        Text(
                          '${(volume * 100.0).round()}%',
                          style: const TextStyle(
                            fontSize: 13.0,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),

        /// 亮度🌞 控制条展示
        IgnorePointer(
          ignoring: true,
          child: Align(
            alignment: Alignment.center,
            child: Obx(
              () => AnimatedOpacity(
                curve: Curves.easeInOut,
                opacity: _brightnessIndicator.value ? 1.0 : 0.0,
                duration: pixelDuration(context, PixelMotion.exit),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xFF282A2D),
                    borderRadius: BorderRadius.all(Radius.circular(64)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Icon(
                        _brightnessValue.value < 1.0 / 3.0
                            ? Icons.brightness_low
                            : _brightnessValue.value < 2.0 / 3.0
                            ? Icons.brightness_medium
                            : Icons.brightness_high,
                        color: Colors.white,
                        size: 18.0,
                      ),
                      const SizedBox(width: 2.0),
                      Text(
                        '${(_brightnessValue.value * 100.0).round()}%',
                        style: const TextStyle(
                          fontSize: 13.0,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),

        // 头部、底部控制条
        Positioned.fill(
          top: -1,
          bottom: -1,
          child: ClipRect(
            child: RepaintBoundary(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  AppBarAni(
                    isTop: true,
                    controller: _animationController,
                    isFullScreen: isFullScreen,
                    removeSafeArea: plPlayerController.removeSafeArea,
                      child: widget.headerControl,
                  ),
                  AppBarAni(
                    isTop: false,
                    controller: _animationController,
                    isFullScreen: isFullScreen,
                    removeSafeArea: plPlayerController.removeSafeArea,
                    child:
                        widget.bottomControl ??
                        (widget.docked && !isFullScreen
                        ? buildBottomControl(videoDetailController, false)
                        : BottomControl(
                          maxWidth: maxWidth,
                          isFullScreen: isFullScreen,
                          animCtr: _animationController,
                          controller: plPlayerController,
                          videoDetailController: videoDetailController,
                          buildBottomControl: () => buildBottomControl(
                            videoDetailController,
                            maxWidth > maxHeight,
                          ),
                        )),
                  ),
                ],
              ),
            ),
          ),
        ),

        // Positioned(
        //   right: 25,
        //   top: 125,
        //   child: FilledButton.tonal(
        //     onPressed: () {
        //       transformationController.value = Matrix4.identity()
        //         ..translate(0.5, 0.5)
        //         ..scale(0.5)
        //         ..translate(-0.5, -0.5);

        //       showRestoreScaleBtn.value = true;
        //     },
        //     child: const Text('scale'),
        //   ),
        // ),
        Obx(
          () =>
              showRestoreScaleBtn.value && plPlayerController.showControls.value
              ? Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 95),
                    child: FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: colorScheme.secondaryContainer,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.all(15),
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.all(
                            Radius.circular(6),
                          ),
                        ),
                      ),
                      onPressed: () async {
                        if (_resetZoom != null) return;
                        final animController = _resetZoom = AnimationController(
                          vsync: this,
                          duration: const Duration(milliseconds: 255),
                        );
                        final anim = animController.drive(
                          Matrix4Tween(
                            begin: _transformationController.value,
                            end: Matrix4.identity(),
                          ).chain(CurveTween(curve: Curves.easeOut)),
                        );
                        void listener() {
                          _transformationController.value = anim.value;
                        }

                        animController.addListener(listener);
                        await animController.forward(from: 0);
                        _resetZoom = null;
                        animController
                          ..removeListener(listener)
                          ..dispose();
                        // Tween 终值可能有残差，显式归位
                        if (mounted) {
                          _transformationController.value = Matrix4.identity();
                        }
                      },
                      child: const Text('还原屏幕'),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),

        /// 进度条 live模式下禁用
        if (!isLive && (!widget.docked || isFullScreen))
          Positioned(
            bottom: -2.2,
            left: 0,
            right: 0,
            child: Obx(
              () {
                final showControls = plPlayerController.showControls.value;
                final bool offstage;
                switch (plPlayerController.progressType) {
                  case .alwaysShow:
                    offstage = showControls;
                  case .alwaysHide:
                    if (!plPlayerController.isSeeking.value) {
                      return const SizedBox.shrink();
                    }
                    offstage = showControls;
                  case .onlyShowFullScreen:
                    offstage =
                        showControls ||
                        (!isFullScreen && !plPlayerController.isSeeking.value);
                  case .onlyHideFullScreen:
                    offstage =
                        showControls ||
                        (isFullScreen && !plPlayerController.isSeeking.value);
                }
                return Offstage(
                  offstage: offstage,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.bottomCenter,
                    children: [
                      Obx(
                        () => ProgressBar(
                          progress: plPlayerController.progress,
                          buffered: plPlayerController.buffered.value,
                          total: plPlayerController.duration.value,
                          progressBarColor: primary,
                          baseBarColor: const Color(0x33FFFFFF),
                          bufferedBarColor: bufferedBarColor,
                          thumbColor: primary,
                          thumbGlowColor: thumbGlowColor,
                          barHeight: 3.5,
                          thumbRadius: 2.5,
                        ),
                      ),
                      if (plPlayerController.enableBlock &&
                          videoDetailController.segmentProgressList.isNotEmpty)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0.75,
                          child: SegmentProgressBar(
                            segments: videoDetailController.segmentProgressList,
                          ),
                        ),
                if (
                          plPlayerController.showViewPoints &&
                          videoDetailController.viewPointList.isNotEmpty &&
                          !videoDetailController.showVP.value)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0.75,
                          child: ViewPointDividerBar(
                            segments: videoDetailController.viewPointList,
                            progress: plPlayerController.duration.value > 0
                                ? plPlayerController.position.value /
                                      plPlayerController.duration.value
                                : 0.0,
                          ),
                        ),
                if (
                          plPlayerController.showViewPoints &&
                          videoDetailController.viewPointList.isNotEmpty &&
                          videoDetailController.showVP.value)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4.25),
                          child: ViewPointSegmentProgressBar(
                            segments: videoDetailController.viewPointList,
                            onSeek: PlatformUtils.isMobile
                                ? (position) {
                                    if (!plPlayerController
                                        .controlsLock
                                        .value) {
                                      plPlayerController.seekTo(position);
                                    }
                                  }
                                : null,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),

        if (!isLive && plPlayerController.showSeekPreview)
          Positioned.fill(
            child: buildSeekPreviewWidget(
              plPlayerController,
              maxWidth,
              maxHeight,
              () => mounted,
            ),
          ),

        if (plPlayerController.usesFullscreenLayout) ...[
          _buildLayoutSide(PlayerLayoutRegion.left),
          _buildLayoutSide(PlayerLayoutRegion.right),
          ] else if (isFullScreen) ...[
          // 锁（左侧）
          if (plPlayerController.showFsLockBtn && !lockBtnOnRight)
            ViewSafeArea(
              right: false,
              left: !plPlayerController.removeSafeArea,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionalTranslation(
                  translation: const Offset(1, -0.4),
                  child: Obx(
                    () => Offstage(
                      offstage: !plPlayerController.showControls.value,
                      child: _buildLockBtn(),
                    ),
                  ),
                ),
              ),
            ),

          // 截图 / 锁定（右侧）
          if (plPlayerController.showFsScreenshotBtn || lockBtnOnRight)
            ViewSafeArea(
              left: false,
              right: !plPlayerController.removeSafeArea,
              child: Obx(
                () => Align(
                  alignment: Alignment.centerRight,
                  child: FractionalTranslation(
                    translation: Offset(-1, lockBtnOnRight ? 0 : -0.4),
                    child: Offstage(
                      offstage: !plPlayerController.showControls.value,
                      child: lockBtnOnRight
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (plPlayerController.showFsScreenshotBtn) ...[
                                  _buildScreenshotBtn(),
                                  const SizedBox(height: 20),
                                ],
                                _buildLockBtn(),
                              ],
                            )
                          : _buildScreenshotBtn(),
                    ),
                  ),
                ),
              ),
            ),
        ],

        Obx(() {
          if (plPlayerController.startupFailed.value) {
            if (plPlayerController.fetchingTracks.value) {
              return const Center(child: sdk.CircularProgressIndicator());
            }
            return Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: plPlayerController.refreshPlayer,
                    icon: const Icon(Icons.refresh),
                    label: Text(plPlayerController.focusFailed ? '重新申请音频焦点'
                        : '${plPlayerController.startupFailureReason} · V03 重试'),
                  ),
                  if (plPlayerController.canRestartFromBeginning)
                    FilledButton.tonal(
                      onPressed: plPlayerController.restartFromBeginning,
                      child: const Text('从头播放'),
                    ),
                ],
              ),
            );
          }
          if (plPlayerController.dataStatus.loading ||
              (plPlayerController.isBuffering.value &&
                  plPlayerController.playerStatus.isPlaying)) {
            return Center(
              child: GestureDetector(
                onTap: plPlayerController.refreshPlayer,
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [Colors.black26, Colors.transparent],
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      RepaintBoundary(
                        child: SizedBox.square(
                          dimension: 32,
                          child: MediaQuery.disableAnimationsOf(context)
                              ? const Icon(Icons.hourglass_empty_rounded,
                                  color: Colors.white, semanticLabel: '加载中')
                              : const LoadingIndicator(color: Colors.white, semanticsLabel: '加载中'),
                        ),
                      ),
                      if (plPlayerController.isBuffering.value)
                        Obx(() {
                          final buffered = plPlayerController.buffered.value;
                          if (buffered == 0) {
                            return const Text(
                              '加载中...',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            );
                          }
                          return Text(
                            DurationUtils.formatDuration(buffered),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              ),
            );
          } else {
            return const SizedBox.shrink();
          }
        }),

        /// 点击 快进/快退
        if (!isLive)
          Obx(() {
            final mountSeekBackwardButton =
                plPlayerController.mountSeekBackwardButton.value;
            final mountSeekForwardButton =
                plPlayerController.mountSeekForwardButton.value;
            return mountSeekBackwardButton || mountSeekForwardButton
                ? Positioned.fill(
                    child: Row(
                      children: [
                        if (mountSeekBackwardButton)
                          Expanded(
                            child: TweenAnimationBuilder<double>(
                              tween: Tween<double>(begin: 0.0, end: 1.0),
                              duration: const Duration(milliseconds: 500),
                              builder: (context, value, child) => Opacity(
                                opacity: value,
                                child: child,
                              ),
                              child: BackwardSeekIndicator(
                                duration:
                                    plPlayerController.fastForBackwardDuration,
                                onSubmitted: (Duration value) {
                                  plPlayerController
                                    ..mountSeekBackwardButton.value = false
                                    ..onBackward(value);
                                },
                              ),
                            ),
                          ),
                        const Spacer(flex: 2),
                        if (mountSeekForwardButton)
                          Expanded(
                            child: TweenAnimationBuilder<double>(
                              tween: Tween<double>(begin: 0.0, end: 1.0),
                              duration: const Duration(milliseconds: 500),
                              builder: (context, value, child) => Opacity(
                                opacity: value,
                                child: child,
                              ),
                              child: ForwardSeekIndicator(
                                duration:
                                    plPlayerController.fastForBackwardDuration,
                                onSubmitted: (Duration value) {
                                  plPlayerController
                                    ..mountSeekForwardButton.value = false
                                    ..onForward(value);
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
                  )
                : const SizedBox.shrink();
          }),
      ],
    );
    if (PlatformUtils.isDesktop) {
      return Obx(
        () => MouseRegion(
          cursor: !plPlayerController.showControls.value && isFullScreen
              ? SystemMouseCursors.none
              : MouseCursor.defer,
          onEnter: (_) => plPlayerController.controls = true,
          onHover: (_) => plPlayerController.controls = true,
          onExit: (_) => plPlayerController.controls =
              widget.videoDetailController?.showSteinEdgeInfo.value ?? false,
          child: child,
        ),
      );
    }
    return child;
  }

  Widget get _videoWidget {
    return LayoutBuilder(
      builder: (context, constraints) {
        final useConstraints = constraints.hasBoundedWidth && constraints.hasBoundedHeight &&
            constraints.maxWidth > 0 && constraints.maxHeight > 0;

        final double currentWidth = useConstraints
            ? constraints.maxWidth.clamp(0.0, double.infinity)
            : maxWidth;
        final double currentHeight = useConstraints
            ? constraints.maxHeight.clamp(0.0, double.infinity)
            : maxHeight;

        // 确保容器至少有一个最小有效的尺寸，避免播放引擎初始化失败
        final double finalWidth = currentWidth > 0
            ? currentWidth
            : (maxWidth > 0 ? maxWidth : 16.0);
        final double finalHeight = currentHeight > 0
            ? currentHeight
            : (maxHeight > 0 ? maxHeight : 9.0);

        return Container(
          clipBehavior: .none,
          width: finalWidth,
          height: finalHeight,
          color: widget.fill,
          child: Obx(
            () => MouseInteractiveViewer(
              scaleEnabled: !plPlayerController.controlsLock.value,
              rotateEnabled: plPlayerController.enablePinchRotate,
              pointerSignalFallback: plPlayerController.enableScrollVolume
                  ? _onPointerSignal
                  : null,
              onPointerPanZoomUpdate: _onPointerPanZoomUpdate,
              onPointerPanZoomEnd: _onPointerPanZoomEnd,
              onPointerDown: _onPointerDown,
              onPointerUp: _onPointerUp,
              onPointerCancel: _onPointerCancel,
              onPanStart: _onPanStart,
              onPanUpdate: _onPanUpdate,
              onPanEnd: _onPanEnd,
              onScaleUpdate: _onScaleUpdate,
              scaleGestureRecognizer: _scaleGestureRecognizer,
              panEnabled: false,
              minScale: plPlayerController.enableShrinkVideoSize ? 0.75 : 1,
              maxScale: 2.0,
              boundaryMargin: plPlayerController.enableShrinkVideoSize
                  ? const .all(double.infinity)
                  : .zero,
              panAxis: .aligned,
              transformationController: _transformationController,
              childKey: _videoKey,
              child: RepaintBoundary(
                key: _videoKey,
                child: Obx(
                  () {
                    final videoFit = plPlayerController.videoFit.value;
                    final surface = plPlayerController.videoController;
                    if (surface == null) return const SizedBox.shrink();
                    return Transform.flip(
                      flipX: plPlayerController.flipX.value,
                      flipY: plPlayerController.flipY.value,
                      child: FittedBox(
                        fit: videoFit.boxFit,
                        alignment: widget.alignment,
                        child: SimpleVideo(
                          controller: surface,
                          fill: widget.fill,
                          aspectRatio: videoFit.aspectRatio,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _screenshotWebp() async {
    if (_exportingClip || plPlayerController.isLive) return;
    final ctr = plPlayerController;
    final player = ctr.videoPlayerController;
    final videoInfo = videoDetailController.data;
    final videos = videoInfo.dash?.video;
    final duration = ctr.durationInMilliseconds / 1000.0;
    if (videos == null || videos.isEmpty || player == null || duration <= 0) {
      SmartDialog.showToast('当前视频无法导出动图');
      return;
    }

    final source = ctr.dataSource;
    bool current() =>
        mounted &&
        !videoDetailController.isClosed &&
        identical(player, ctr.videoPlayerController) &&
        identical(source, ctr.dataSource) &&
        identical(videoInfo, videoDetailController.data);

    final ids = videos.availableVideoQualities;
    var selected = ids.min;
    var quality = WebpQuality.standard;
    final currentPos = math.min(ctr.positionInMilliseconds / 1000.0, duration);
    final segment = Pair(
      first: currentPos,
      second: math.min(currentPos + 2, duration),
    );
    final model = PostSegmentModel(
      segment: segment,
      category: SegmentType.sponsor,
      actionType: ActionType.skip,
    );
    final isPlaying = ctr.playerStatus.isPlaying;
    _exportingClip = true;
    File? file;
    try {
      if (isPlaying) await ctr.pause();
      if (!mounted || !current()) return;
      final theme = Theme.of(context);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('动态截图'),
          content: SingleChildScrollView(
            child: Column(
              spacing: 12,
              mainAxisSize: MainAxisSize.min,
              children: [
                PostPanel.segmentWidget(
                  theme,
                  item: model,
                  currentPos: () => currentPos,
                  videoDuration: duration,
                ),
                PopupMenuText<int>(
                  title: '选择画质',
                  value: () => selected,
                  onSelected: (value) {
                    selected = value;
                    return false;
                  },
                  itemBuilder: (_) => [
                    for (final id in ids)
                      PopupMenuItem<int>(
                        value: id,
                        child: Text(VideoQuality.fromCode(id).desc),
                      ),
                  ],
                  getSelectTitle: (id) => VideoQuality.fromCode(id).shortDesc,
                ),
                PopupMenuText<WebpQuality>(
                  title: 'WebP 质量',
                  value: () => quality,
                  onSelected: (value) {
                    quality = value;
                    return false;
                  },
                  itemBuilder: (_) => [
                    for (final option in WebpQuality.values)
                      PopupMenuItem(value: option, child: Text(option.label)),
                  ],
                  getSelectTitle: (option) => option.label,
                ),
                Text(
                  '每秒 10 帧，最长 ${AnimatedWebp.maxSeconds} 秒，文件上限 64 MiB。',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () {
                final length = segment.second - segment.first;
                if (!length.isFinite || length <= 0 ||
                    length > AnimatedWebp.maxSeconds ||
                    segment.first < 0 || segment.second > duration) {
                  SmartDialog.showToast('请选择视频内不超过 ${AnimatedWebp.maxSeconds} 秒的片段');
                  return;
                }
                Navigator.pop(context, true);
              },
              child: const Text('确定'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted || !current() ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }

      final video = videoDetailController.findVideoByQa(selected);
      final exporter = AnimatedWebp();
      _clipExport = exporter;
      final navigator = Navigator.of(context, rootNavigator: true);
      final route = sdk.DialogRoute<void>(
        context: context,
        builder: (_) => sdk.Dialog(
          child: LoadingWidget(progress: exporter.progress, msg: '正在导出动图，返回可取消'),
        ),
      );
      var finished = false;
      unawaited(navigator.push<void>(route).whenComplete(() {
        if (!finished) unawaited(exporter.cancel());
      }));
      try {
        file = await exporter.export(video.playUrls, segment.first, segment.second, quality);
      } finally {
        finished = true;
        if (navigator.mounted && route.isActive) navigator.removeRoute(route);
      }
      if (!current()) return;
      if (file == null) {
        SmartDialog.showToast('动图导出失败或已取消');
        return;
      }
      await ImageUtils.saveFileImg(
        filePath: file.path,
        fileName: '${ctr.cid}-${segment.first.toStringAsFixed(3)}_${segment.second.toStringAsFixed(3)}.webp',
        needToast: true,
      );
    } catch (_) {
      if (current()) SmartDialog.showToast('动图导出失败，请尝试较低画质或更短的片段');
    } finally {
      _clipExport = null;
      _exportingClip = false;
      try {
        await file?.delete();
      } on FileSystemException {
        // The cache can be evicted by Android at any time.
      }
      if (mounted && isPlaying && current() &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true) {
        await ctr.play();
      }
    }
  }
}

/// 主/副字幕双栏选择面板(双语字幕)。
/// 左栏选主字幕，右栏选副字幕，
/// 同一轨不能同时为主副,已被另一栏选中的项置灰。
class _SubtitleSelectPanel extends StatelessWidget {
  const _SubtitleSelectPanel({required this.controller});

  final VideoDetailController controller;

  static const _headerStyle = TextStyle(color: Colors.white70, fontSize: 12);
  static const _itemStyle = TextStyle(color: Colors.white, fontSize: 13);
  static const _disabledStyle = TextStyle(color: Colors.white38, fontSize: 13);

  Widget _item({
    required String label,
    required bool selected,
    required bool disabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: disabled ? null : onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: disabled ? _disabledStyle : _itemStyle,
              ),
            ),
            if (selected)
              const Icon(Icons.check, size: 16, color: Colors.white),
          ],
        ),
      ),
    );
  }

  Widget _column({
    required String title,
    required int selectedIndex,
    required int disabledIndex,
    required ValueChanged<int> onSelect,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 32,
          child: Center(child: Text(title, style: _headerStyle)),
        ),
        _item(
          label: '关闭',
          selected: selectedIndex == 0,
          disabled: false,
          onTap: () => onSelect(0),
        ),
        ...controller.subtitles.mapIndexed(
          (i, e) => _item(
            label: e.lanDoc ?? e.lan,
            selected: selectedIndex == i + 1,
            disabled: disabledIndex == i + 1,
            onTap: () => onSelect(i + 1),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Obx(
      () {
        final primary = controller.vttSubtitlesIndex.value;
        final secondary = controller.vttSecondarySubtitlesIndex.value;
        return SizedBox(
          width: 300,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _column(
                    title: '主字幕',
                    selectedIndex: primary,
                    disabledIndex: secondary,
                    onSelect: controller.setSubtitle,
                  ),
                ),
                const VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: Colors.white24,
                ),
                Expanded(
                  child: _column(
                    title: '副字幕',
                    selectedIndex: secondary,
                    disabledIndex: primary,
                    onSelect: controller.setSecondarySubtitle,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
