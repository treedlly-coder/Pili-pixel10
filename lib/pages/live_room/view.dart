import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/flutter/popup_menu.dart';
import 'package:PiliPlus/common/widgets/flutter/pop_scope.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/route_aware_mixin.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/models/common/live/live_contribution_rank_type.dart';
import 'package:PiliPlus/models_new/live/live_room_info_h5/data.dart';
import 'package:PiliPlus/pages/common/publish/publish_route.dart';
import 'package:PiliPlus/pages/fans_medal/controller.dart';
import 'package:PiliPlus/pages/fans_medal/medal_setting_mixin.dart';
import 'package:PiliPlus/pages/live_room/contribution_rank/controller.dart';
import 'package:PiliPlus/pages/live_room/contribution_rank/view.dart';
import 'package:PiliPlus/pages/live_room/controller.dart';
import 'package:PiliPlus/pages/live_room/medal/medal_mixin.dart';
import 'package:PiliPlus/pages/live_room/widgets/bottom_control.dart';
import 'package:PiliPlus/pages/live_room/widgets/header_control.dart';
import 'package:PiliPlus/pages/video/widgets/player_focus.dart';
import 'package:PiliPlus/pages/webview/view.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/utils/fullscreen.dart';
import 'package:PiliPlus/plugin/pl_player/view/view.dart';
import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/extension/size_ext.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/max_screen_size.dart';
import 'package:PiliPlus/utils/mobile_observer.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/share_utils.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';

const baseWhite = Color(0xFFEEEEEE);

class LiveRoomPage extends StatefulWidget {
  const LiveRoomPage({super.key});

  @override
  State<LiveRoomPage> createState() => _LiveRoomPageState();
}

class _LiveRoomPageState extends State<LiveRoomPage>
    with
        WidgetsBindingObserver,
        RouteAware,
        RouteAwareMixin,
        MedalSettingMixin,
        LiveMedalMixin {
  PlayOwner get _playOwner => (tag: heroTag, type: null);
  final String heroTag = Utils.generateRandomString(6);
  @override
  late final LiveRoomController liveController;
  late PlPlayerController plPlayerController;
  bool get isFullScreen => plPlayerController.isFullScreen.value;
  @override
  ThemeData get pageTheme => ThemeUtils.darkTheme;
  @override
  ColorScheme get colorScheme => ThemeUtils.darkTheme.colorScheme;
  @override
  FansMedalController get medalController => liveController.medalController;

  int _liveResumeEpoch = 0;
  int _liveResumeHandledEpoch = -1;
  bool _liveRoomAway = false;
  Future<void>? _liveResumeFuture;

  late final GlobalKey pageKey = GlobalKey();
  late final GlobalKey playerKey = GlobalKey();

  bool _liveRoomUpdateScheduled = false;

  void _performUpdate() {
    if (!mounted || _liveRoomUpdateScheduled) {
      return;
    }

    _liveRoomUpdateScheduled = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _liveRoomUpdateScheduled = false;
        if (!mounted) {
          return;
        }
        setState(() {});
      })
      ..ensureVisualUpdate();
  }

  @override
  void initState() {
    super.initState();
    addObserverMobile(this);
    liveController = Get.put(
      LiveRoomController(heroTag),
      tag: heroTag,
    );
    plPlayerController = liveController.plPlayerController
      ..addStatusLister(playerListener);
    _setPlayCallBack();
      plPlayerController.isLive = true;
      if (plPlayerController.removeSafeArea) {
        hideSystemBar();
      }
  }

  void _setPlayCallBack() {
    PlPlayerController.setPlayCallBack(
      plPlayerController.play,
      playOwner: _playOwner,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (plPlayerController.removeSafeArea) {
      padding = .zero;
    } else {
      padding = MediaQuery.viewPaddingOf(context);
    }
    final size = MediaQuery.sizeOf(context);
    maxWidth = size.width;
    maxHeight = size.height;
    isWindowMode = MaxScreenSize.isWindowMode(
      width: maxWidth * plPlayerController.uiScale,
      height: maxHeight * plPlayerController.uiScale,
    );
    isPortrait = size.isPortrait;
    plPlayerController.screenRatio = maxHeight / maxWidth;
  }

  int _onPushPopupRoute() {
    return _beginLiveRoomLeave();
  }

  Future<void> _onPopPopupRoute(int resumeEpoch) {
    return _requestLiveRoomResume(resumeEpoch);
  }

  @override
  void didPopNext() {
    _requestLiveRoomResume(_liveResumeEpoch);
    super.didPopNext();
  }

  Future<void> _onPopNext() async {
    final resumeEpoch = _liveResumeEpoch;
    final (:shouldPlay, :needsRecovery) = _prepareLiveRoomResume();

    if (needsRecovery && !liveController.isUnstartedRoom.value) {
      await liveController.playerInit(autoplay: shouldPlay);
      if (!_canResumeLiveRoom(resumeEpoch)) return;
      plPlayerController = liveController.plPlayerController;
      liveController.isLoaded.refresh();
    }

    if (!_canResumeLiveRoom(resumeEpoch)) return;
    if (!liveController.isUnstartedRoom.value &&
        !_hasLiveRoomSource(plPlayerController)) {
      throw StateError('直播播放源恢复失败');
    }

    if (!plPlayerController.isLive) {
      plPlayerController.isLive = true;
      liveController.isLoaded.refresh();
    }
    _setPlayCallBack();
    liveController.startService();

    if (!liveController.isUnstartedRoom.value) {
      await _restoreLiveRoomPlayback(shouldPlay, resumeEpoch);
    }

    if (!_canResumeLiveRoom(resumeEpoch)) return;
    plPlayerController.addStatusLister(playerListener);
    _performUpdate();
  }

  @override
  void didPushNext() {
    _beginLiveRoomLeave();
    removeObserverMobile(this);
    plPlayerController.removeStatusLister(playerListener);
    // 未开播时内容就是弹幕流本身，不能随播放状态关闭
    if (liveController.isUnstartedRoom.value) {
      super.didPushNext();
      return;
    }

      liveController
        ..stopService()
        ..isPlaying = plPlayerController.playerStatus.isPlaying;
    plPlayerController.pause();
    super.didPushNext();
  }

  void playerListener(PlayerStatus status) {
    if (liveController.isUnstartedRoom.value) {
      return;
    }
    if (status.isPlaying) {
      liveController..startService();
    } else {
      liveController..stopService();
    }
  }

  @override
  void dispose() {
      videoPlayerServiceHandler?.onVideoDetailDispose(heroTag);
    removeObserverMobile(this);
    if (Platform.isAndroid && !plPlayerController.setSystemBrightness) {
      ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
    }
      PlPlayerController.setPlayCallBack(null);
    plPlayerController.removeStatusLister(playerListener);
      plPlayerController.dispose();
    for (final e in LiveContributionRankType.values) {
      Get.delete<ContributionRankController>(
        tag: '${liveController.roomId}${e.name}',
      );
    }

      Get.delete<LiveRoomController>(tag: heroTag, force: true);

    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (plPlayerController.visible = state == .resumed) {
      if (plPlayerController.playerStatus.isPlaying)
        liveController.startService();
    } else if (state == .paused) {
      liveController.stopService();
      plPlayerController.pause();
    }
  }

  late double maxWidth;
  late double maxHeight;
  bool isWindowMode = false;
  late EdgeInsets padding;
  late bool isPortrait;

  @override
  Widget build(BuildContext context) {
    Widget child = childWhenDisabled;
    if (plPlayerController.keyboardControl) {
      child = PlayerFocus(
        plPlayerController: plPlayerController,
        onRefresh: liveController.queryLiveUrl,
        child: child,
      );
    }
    // 页面根参照系：归位目标矩形以此量取
    return Theme(
        data: pageTheme,
        child: child,
    );
  }

  Widget videoPlayerPanel(
    bool isFullScreen, {
    required double width,
    required double height,
    Color fill = Colors.black,
    Alignment alignment = Alignment.center,
  }) {
    liveController.isFullScreen = isFullScreen;
    Widget player = Obx(
      key: playerKey,
      () {
        if (liveController.isUnstartedRoom.value) {
          return _unstartedPanel(width);
        }
        if (liveController.isLoaded.value && plPlayerController.isLive) {
          final roomInfoH5 = liveController.roomInfoH5.value;
          return PLVideoPlayer(
            maxWidth: width,
            maxHeight: height,
            fill: fill,
            alignment: alignment,
            plPlayerController: plPlayerController,
            headerControl: LiveHeaderControl(
              key: liveController.headerKey,
              title: roomInfoH5?.roomInfo?.title,
              upName: roomInfoH5?.anchorInfo?.baseInfo?.uname,
              plPlayerController: plPlayerController,
              isPortrait: isPortrait,
              liveController: liveController,
              onlineWidget: onlineWidget,
            ),
            bottomControl: BottomControl(
              plPlayerController: plPlayerController,
              liveRoomCtr: liveController,
              onRefresh: liveController.queryLiveUrl,
            ),
          );
        }
        return const SizedBox.shrink();
      },
    );
    final Widget result = popScope(
      canPop: _canPopPage,
      onPopInvokedWithResult: _onPopInvokedWithResult,
      child: player,
    );
    return result;
  }

  Widget _unstartedPanel(double width) {
    return Obx(() {
      final cover = liveController.roomInfoH5.value?.roomInfo?.cover;
      return Stack(
        fit: StackFit.expand,
        children: [
          if (cover != null && cover.isNotEmpty)
            CachedNetworkImage(
              fit: BoxFit.cover,
              memCacheWidth: width.cacheSize(context),
              imageUrl: ImageUtils.safeThumbnailUrl(cover),
              placeholder: (_, _) => const SizedBox.shrink(),
              errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black),
            )
          else
            Image.asset(
              Assets.livingBackground,
              fit: BoxFit.cover,
              cacheWidth: width.cacheSize(context),
            ),
          const ColoredBox(color: Color(0x66000000)),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    liveController.title.value,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, color: baseWhite),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    liveController.isRoundRoom ? '直播未开始 轮播中' : '直播未开始',
                    style: const TextStyle(fontSize: 13, color: baseWhite),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    });
  }

  bool get _canPopPage => liveController.canPopPage;

  void _onPopInvokedWithResult(bool didPop, Object? result) {
    plPlayerController.onPopInvokedWithResult(
      didPop,
      result,
      pauseOnPop: true,
    );
  }

  int _beginLiveRoomLeave() {
    if (!_liveRoomAway) {
      _liveRoomAway = true;
      _liveResumeEpoch += 1;
      liveController.isPlaying = plPlayerController.playerStatus.isPlaying;
    }
    return _liveResumeEpoch;
  }

  bool _canResumeLiveRoom(int resumeEpoch) {
    return mounted &&
        resumeEpoch == _liveResumeEpoch &&
        (ModalRoute.of(context)?.isCurrent ?? false);
  }

  Future<void> _requestLiveRoomResume(int resumeEpoch) {
    if (!_canResumeLiveRoom(resumeEpoch)) {
      return Future<void>.value();
    }
    if (_liveResumeHandledEpoch == resumeEpoch) {
      return _liveResumeFuture ?? Future<void>.value();
    }

    _liveResumeHandledEpoch = resumeEpoch;
    _liveRoomAway = false;
    final previousResume = _liveResumeFuture;

    final resumeFuture = Future<void>.microtask(() async {
      try {
        if (previousResume != null) {
          await previousResume;
        }
        if (!_canResumeLiveRoom(resumeEpoch)) return;

        removeObserverMobile(this);
        addObserverMobile(this);
        plPlayerController.removeStatusLister(playerListener);

        await _onPopNext();
      } catch (error, stackTrace) {
        logger.e(
          'Failed to resume live room: $error\n$stackTrace',
        );
        if (_canResumeLiveRoom(resumeEpoch)) {
          SmartDialog.showToast('直播恢复失败，请退出直播间后重试');
        }
      }
    });

    _liveResumeFuture = resumeFuture;
    return resumeFuture;
  }

  bool _hasLiveRoomSource(PlPlayerController player) {
    return identical(player, PlPlayerController.instance) &&
        player.videoPlayerController != null &&
        player.isLive &&
        player.roomId == liveController.roomId &&
        player.cid == null &&
        player.dataStatus.value == DataStatus.loaded;
  }

  ({bool shouldPlay, bool needsRecovery}) _prepareLiveRoomResume() {
    final ownerBeforeCleanup = PlPlayerController.playOwner;
    final bool shouldPlay =
        !liveController.isUnstartedRoom.value &&
        (liveController.isPlaying ?? plPlayerController.playerStatus.isPlaying);

    plPlayerController = liveController.plPlayerController;

    final bool needsRecovery =
        !_hasLiveRoomSource(plPlayerController) ||
        (ownerBeforeCleanup != null &&
            ownerBeforeCleanup != _playOwner);

    return (
      shouldPlay: shouldPlay,
      needsRecovery: needsRecovery,
    );
  }

  Future<void> _restoreLiveRoomPlayback(
    bool shouldPlay,
    int resumeEpoch,
  ) async {
    if (!_canResumeLiveRoom(resumeEpoch)) return;

    final player = plPlayerController;
    final isPlaying =
        player.videoPlayerController?.state.playing ??
        player.playerStatus.isPlaying;

    if (shouldPlay) {
      if (!isPlaying) {
        await player.play();
      }
      if (!_canResumeLiveRoom(resumeEpoch)) return;
    } else {
      if (isPlaying) {
        await player.pause();
      }
      if (!_canResumeLiveRoom(resumeEpoch)) return;
    }
  }

  Widget get childWhenDisabled {
    return Obx(() {
      final isFullScreen = this.isFullScreen;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          const SizedBox.expand(child: ColoredBox(color: Colors.black)),
          if (!isFullScreen)
            Obx(
              () {
                final appBackground =
                    liveController.roomInfoH5.value?.roomInfo?.appBackground;
                Widget child;
                if (appBackground != null && appBackground.isNotEmpty) {
                  child = CachedNetworkImage(
                    fit: BoxFit.cover,
                    width: maxWidth,
                    height: maxHeight,
                    gaplessPlayback: true,
                    memCacheWidth: maxWidth.cacheSize(context),
                    imageUrl: ImageUtils.safeThumbnailUrl(appBackground),
                    placeholder: (_, _) => const SizedBox.shrink(),
                  );
                } else {
                  child = Image.asset(
                    Assets.livingBackground,
                    fit: BoxFit.cover,
                    width: maxWidth,
                    height: maxHeight,
                    gaplessPlayback: true,
                    cacheWidth: maxWidth.cacheSize(context),
                  );
                }
                return Positioned.fill(
                  child: Opacity(opacity: 0.6, child: child),
                );
              },
            ),
          ScaffoldLayout(
            appBar: isWindowMode && isFullScreen && !isPortrait
                ? null
                : _buildAppBar(isFullScreen),
            body: isPortrait
                ? Obx(
                    () {
                      if (liveController.isPortrait.value) {
                        return _buildPP(isFullScreen);
                      }
                      return _buildPH(isFullScreen);
                    },
                  )
                : _buildBodyH(isFullScreen),
          ),
        ],
      );
    });
  }

  Widget _buildPH(bool isFullScreen) {
    final height = maxWidth / Style.aspectRatio16x9;
    final videoHeight = isFullScreen
        ? maxHeight - (isWindowMode && !isPortrait ? 0 : padding.top)
        : height;
    final bottomHeight = maxHeight - padding.top - height - kToolbarHeight;
    return Column(
      children: [
        SizedBox(
          width: maxWidth,
          height: videoHeight,
          child: videoPlayerPanel(
            isFullScreen,
            width: maxWidth,
            height: videoHeight,
          ),
        ),
        Offstage(
          offstage: isFullScreen,
          child: SizedBox(
            width: maxWidth,
            height: max(0, bottomHeight),
            child: _buildBottomWidget,
          ),
        ),
      ],
    );
  }

  Widget _buildPP(bool isFullScreen) {
    final bottomHeight = 70 + padding.bottom;
    final videoHeight = isFullScreen
        ? maxHeight - (isWindowMode && !isPortrait ? 0 : padding.top)
        : maxHeight - bottomHeight;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          bottom: isFullScreen ? 0 : bottomHeight,
          child: videoPlayerPanel(
            width: maxWidth,
            height: videoHeight,
            isFullScreen,
            alignment: isFullScreen ? Alignment.center : Alignment.topCenter,
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: bottomHeight,
          child: Offstage(
            offstage: isFullScreen,
            child: _buildInputWidget,
          ),
        ),
      ],
    );
  }

  Widget get onlineWidget => GestureDetector(
    onTap: _showRank,
    child: const Text(
      '高能观众',
      style: TextStyle(fontSize: 12, color: Colors.white),
    ),
  );

  void _showRank() {
    if (liveController.ruid case final ruid?) {
      final resumeEpoch = _onPushPopupRoute();
      final heightFactor = PlatformUtils.isMobile && !isPortrait ? 1.0 : 0.7;
      showModalBottomSheet(
        context: context,
        useSafeArea: true,
        clipBehavior: .hardEdge,
        isScrollControlled: true,
        constraints: const BoxConstraints(maxWidth: 450),
        builder: (context) => FractionallySizedBox(
          widthFactor: 1.0,
          heightFactor: heightFactor,
          child: ContributionRankPanel(
            ruid: ruid,
            roomId: liveController.roomId,
          ),
        ),
      ).whenComplete(() => _onPopPopupRoute(resumeEpoch));
    }
  }

  PreferredSizeWidget _buildAppBar(bool isFullScreen) {
    return AppBar(
      primary: !plPlayerController.removeSafeArea,
      toolbarHeight: isFullScreen ? 0 : null,
      backgroundColor: Colors.transparent,
      foregroundColor: Colors.white,
      titleTextStyle: const TextStyle(color: Colors.white),
      title: isFullScreen
          ? null
          : Obx(
              () {
                RoomInfoH5Data? roomInfoH5 = liveController.roomInfoH5.value;
                if (roomInfoH5 == null) {
                  return const SizedBox.shrink();
                }
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () =>
                      Get.toNamed('/member?mid=${roomInfoH5.roomInfo?.uid}'),
                  child: Row(
                    spacing: 10,
                    mainAxisSize: .min,
                    children: [
                      NetworkImgLayer(
                        width: 34,
                        height: 34,
                        type: .avatar,
                        src: roomInfoH5.anchorInfo!.baseInfo!.face,
                      ),
                      Flexible(
                        child: Column(
                          spacing: 1,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              spacing: 10,
                              mainAxisSize: .min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Flexible(
                                  child: Text(
                                    roomInfoH5.anchorInfo!.baseInfo!.uname!,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                onlineWidget,
                              ],
                            ),
                            Row(
                              spacing: 10,
                              mainAxisSize: .min,
                              children: [
                                liveController.watchedWidget,
                                liveController.timeWidget,
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
      actions: [
        // IconButton(
        //   tooltip: '刷新',
        //   onPressed: liveController.queryLiveUrl,
        //   icon: const Icon(Icons.refresh, size: 20),
        // ),
        StaticPopupMenuButton(
          icon: const Icon(Icons.more_vert, size: 20),
          itemBuilder: (BuildContext context) {
            final liveUrl =
                'https://live.bilibili.com/${liveController.roomId}';
            return [
              if (kDebugMode || liveController.isMainLogin)
                PopupMenuItem(
                  onTap: () => Get.key.currentState!.push(
                    PublishRoute(
                      transitionDuration: const Duration(milliseconds: 120),
                      transitionBuilder: (_, animation, _, child) =>
                          FadeTransition(opacity: animation, child: child),
                      pageBuilder: (_, _, _) => SafeArea(
                        child: Align(
                          heightFactor: 1.0,
                          alignment: .bottomCenter,
                          child: ConstrainedBox(
                            constraints: const .new(maxWidth: 600),
                            child: WebviewPage(
                              url: liveController.fansPanelUrl,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  child: const Row(
                    spacing: 10,
                    mainAxisSize: .min,
                    children: [
                      Icon(Icons.favorite_border, size: 19),
                      Text('粉丝团'),
                    ],
                  ),
                ),
              PopupMenuItem(
                onTap: () => Utils.copyText(liveUrl),
                child: const Row(
                  spacing: 10,
                  mainAxisSize: .min,
                  children: [
                    Icon(Icons.copy, size: 19),
                    Text('复制链接'),
                  ],
                ),
              ),
              if (PlatformUtils.isMobile)
                PopupMenuItem(
                  onTap: () => ShareUtils.shareText(liveUrl),
                  child: const Row(
                    spacing: 10,
                    mainAxisSize: .min,
                    children: [
                      Icon(Icons.share, size: 19),
                      Text('分享直播间'),
                    ],
                  ),
                ),
              PopupMenuItem(
                onTap: () => PageUtils.inAppWebview(liveUrl, off: true),
                child: const Row(
                  spacing: 10,
                  mainAxisSize: .min,
                  children: [
                    Icon(Icons.open_in_browser, size: 19),
                    Text('浏览器打开'),
                  ],
                ),
              ),
              if (liveController.roomInfoH5.value != null)
                PopupMenuItem(
                  onTap: () {
                    try {
                      RoomInfoH5Data roomInfo =
                          liveController.roomInfoH5.value!;
                      PageUtils.pmShare(
                        this.context,
                        content: {
                          "cover": roomInfo.roomInfo!.cover!,
                          "sourceID": liveController.roomId.toString(),
                          "title": roomInfo.roomInfo!.title!,
                          "url": liveUrl,
                          "authorID": roomInfo.roomInfo!.uid.toString(),
                          "source": "直播",
                          "desc": roomInfo.roomInfo!.title!,
                          "author": roomInfo.anchorInfo!.baseInfo!.uname,
                        },
                      );
                    } catch (e) {
                      SmartDialog.showToast(e.toString());
                    }
                  },
                  child: const Row(
                    spacing: 10,
                    mainAxisSize: .min,
                    children: [
                      Icon(Icons.forward_to_inbox, size: 19),
                      Text('分享至消息'),
                    ],
                  ),
                ),
            ];
          },
        ),
      ],
    );
  }

  Widget _buildBodyH(bool isFullScreen) {
    double videoWidth =
        clampDouble(maxHeight / maxWidth * 1.08, 0.56, 0.7) * maxWidth;
    final rightWidth = min(400.0, maxWidth - videoWidth - padding.horizontal);
    videoWidth = maxWidth - rightWidth - padding.horizontal;
    final videoHeight = maxHeight - padding.top - kToolbarHeight;
    final width = isFullScreen ? maxWidth : videoWidth;
    final height = isFullScreen
        ? maxHeight - (isWindowMode && !isPortrait ? 0 : padding.top)
        : videoHeight;
    return Padding(
      padding: isFullScreen
          ? EdgeInsets.zero
          : EdgeInsets.only(left: padding.left, right: padding.right),
      child: Row(
        children: [
          Container(
            width: width,
            height: height,
            // 全屏时容器已经铺满，再留 padding.bottom 会顶掉一截视频高度，
            // 表现为底部一条黑边（顶部没有）。全屏应直接铺到边缘。
            margin: isFullScreen
                ? EdgeInsets.zero
                : EdgeInsets.only(bottom: padding.bottom),
            child: videoPlayerPanel(
              isFullScreen,
              fill: Colors.transparent,
              width: width,
              height: height,
            ),
          ),
          Offstage(
            offstage: isFullScreen,
            child: SizedBox(
              width: rightWidth,
              height: videoHeight,
              child: _buildBottomWidget,
            ),
          ),
        ],
      ),
    );
  }

  Widget get _buildBottomWidget =>
      SingleChildScrollView(child: _buildInputWidget);
  Widget get _buildInputWidget => Material(
    color: Theme.of(context).colorScheme.surfaceContainer,
    child: SafeArea(
      top: false,
      child: Obx(() {
        final data = liveController.roomInfoH5.value;
        final name = data?.anchorInfo?.baseInfo?.uname;
        return ListTile(
          leading: const Icon(Icons.live_tv_rounded),
          title: Text(
            data?.roomInfo?.title ?? '直播',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: name == null
              ? null
              : Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: IconButton.filledTonal(
            tooltip: '点赞',
            icon: const Icon(Icons.favorite_outline_rounded),
            onPressed: () {
              if (!liveController.isMainLogin) {
                liveController.toastNotLogin();
                return;
              }
              liveController.onLikeTapDown(null);
              liveController.onLikeTapUp();
            },
          ),
        );
      }),
    ),
  );
}
