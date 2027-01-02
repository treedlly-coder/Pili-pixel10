import 'dart:async';
import 'package:PiliPlus/utils/pixel_covers.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/common/skeleton/video_card_v.dart';
import 'package:PiliPlus/common/sliver_single_child_delegate.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_v.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/rcmd/controller.dart';
import 'package:PiliPlus/pages/rcmd/feed_layout.dart';
import 'package:PiliPlus/pages/home/home_preview_scope.dart';
import 'package:PiliPlus/pages/home/controller.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/pixel_layout.dart';
import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class RcmdPage extends StatefulWidget {
  const RcmdPage({super.key});

  @override
  State<RcmdPage> createState() => _RcmdPageState();
}

class _RcmdPageState extends State<RcmdPage>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  final _cards = Map<BaseRcmdVideoItemModel, VideoCardV>.identity();
  List<dynamic>? _batch;
  final _window = CoverWindow();
  bool _foreground = true, _routeActive = true;
  void _syncWindow() => _window.visibility(_foreground && _routeActive && _selected);

  bool _scrolling = false;
  HomeController? _home;
  StreamSubscription<int>? _navigation;

  bool get _selected {
    final home = _home;
    if (home == null || home.isClosed || !Get.isRegistered<MainController>()) return false;
    final main = Get.find<MainController>();
    final index = main.selectedIndex.value;
    final tab = home.tabController.index;
    return index >= 0 && index < main.navigationBars.length &&
        main.navigationBars[index] == .home &&
        tab >= 0 && tab < home.tabs.length && home.tabs[tab] == .rcmd;
  }

  void _onTabChange() {
    if (!mounted) return;
    _syncWindow();
    if (_selected) return;
    _refreshToken++;
    _endScroll();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (Get.isRegistered<HomeController>()) {
      _home = Get.find<HomeController>();
      _home!.tabController.addListener(_onTabChange);
    }
    if (Get.isRegistered<MainController>()) {
      _navigation = Get.find<MainController>().selectedIndex.listen((_) => _onTabChange());
    }
  }

  @override
  void didHaveMemoryPressure() {
    _cards.clear();
    _window.pressure();
  }

  @override
  void dispose() {
    _navigation?.cancel();
    _home?.tabController.removeListener(_onTabChange);
    WidgetsBinding.instance.removeObserver(this);
    _endScroll();
    _cards.clear();
    _window.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncWindow();
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      _endScroll();
      if (PixelRuntime.enabled) _cards.clear();
    }
  }

  void _endScroll() {
    if (!_scrolling) return;
    _scrolling = false;
    _window.stop();
    PixelRuntime.scroll(false);
  }

  bool _trackScroll(ScrollNotification notification) {
    if (notification.depth != 0 || !PixelRuntime.enabled) return false;
    // Tab, route and lifecycle callbacks already end a scroll when it loses
    // ownership. Avoid repeated controller lookups on each high-rate tick.
    if (notification is ScrollUpdateNotification && _scrolling) {
      _window.move(notification.scrollDelta ?? 0);
      PixelRuntime.scrollFrame(View.of(context));
      return false;
    }
    if (!_selected ||
        !TickerMode.of(context) || ModalRoute.of(context)?.isCurrent == false) return false;
    if (notification is ScrollStartNotification && !_scrolling) {
      _scrolling = true;
      _window.start();
      PixelRuntime.scroll(true, View.of(context));
    } else if (notification is ScrollEndNotification && _scrolling) {
      _endScroll();
    }
    return false;
  }

  // Keep only a small number of immutable widget configurations across
  // pagination. Never capture an index that shifts after a dismissal.
  Widget _card(BaseRcmdVideoItemModel item, double width) {
    final card = _tile(item, width);
    return PixelRuntime.benchmark && item.goto == 'av'
        ? Semantics(identifier: 'pixel_feed_video', child: card) : card;
  }

  VideoCardV _tile(BaseRcmdVideoItemModel item, double width) {
    final hit = _cards[item];
    if (hit != null && hit.tileWidth == width) return hit;
    if (_cards.length >= 36) _cards.remove(_cards.keys.first);
    return _cards[item] = VideoCardV(
      tileWidth: width,
      fromHome: true,
      videoItem: item,
      onRemove: () {
        if (!mounted || controller.isClosed) return;
        final data = controller.loadingState.value.dataOrNull;
        if (data == null) return;
        final index = data.indexWhere((e) => identical(item, e));
        if (index < 0) return;
        final marker = controller.lastRefreshAt;
        if (marker != null && index < marker) controller.lastRefreshAt = marker - 1;
        data.removeAt(index);
        _cards.remove(item);
        controller.loadingState.refresh();
        _window.wake();
      },
    );
  }

  final controller = Get.putOrFind(RcmdController.new);

  int _refreshToken = 0;

  Future<void> _refreshWithFeedback() async {
    final token = ++_refreshToken;
    final before = controller.refreshRevision;
    await controller.onRefresh();
    if (!mounted || !_selected || controller.isClosed || token != _refreshToken ||
        controller.refreshRevision == before || !PixelRuntime.enabled ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        !TickerMode.of(context) || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    pixelTouch(PixelTouch.confirm);
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colorScheme = ColorScheme.of(context);
    final child = Padding(
      padding: const EdgeInsets.symmetric(horizontal: Style.safeSpace),
      child: refreshIndicator(
        key: HomePreviewScope.of(context) ? null : controller.refreshKey,
        onRefresh: _refreshWithFeedback,
        child: NotificationListener<ScrollNotification>(
          onNotification: _trackScroll,
          child: FeedWidthBuilder(
            builder: (availableWidth) {
              final width = gridDelegate.tileWidth(availableWidth);
              final stride = width / gridDelegate.childAspectRatio +
                  gridDelegate.mainAxisExtent + gridDelegate.mainAxisSpacing;
              if (_window.stride != stride) {
                _window.stride = stride;
                _window.wake();
              }
              return CustomScrollView(
                controller: controller.scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  Obx(() => _retry(FeedRetry.refresh)),
                  SliverPadding(
                    padding: const .only(top: 13),
                    sliver: Obx(
                      () => _buildBody(colorScheme, controller.loadingState.value, width),
                    ),
                  ),
                  Obx(() => _retry(FeedRetry.append)),
                  const SliverToBoxAdapter(child: SizedBox(height: 100)),
                ],
              );
            },
          ),
        ),
      ),
    );
    return PixelRuntime.enabled && _home != null && Get.isRegistered<MainController>() &&
        !HomePreviewScope.of(context)
        ? ValueListenableBuilder<bool>(
            valueListenable: PixelRuntime.g5Profile,
            child: child,
            builder: (_, enabled, grid) =>
                CoverViewport(window: _window, profile: enabled, child: grid!),
          ) : child;
  }

  Widget _retry(FeedRetry kind) => SliverToBoxAdapter(
    child: controller.retry.value == kind
        ? TextButton(
            onPressed: controller.retryVisibleFeed,
            child: Text(kind == FeedRetry.refresh
                ? '暂无新推荐，已保留原列表 · 重试' : '未加载更多 · 重试'),
          )
        : null,
  );

  late SliverGridDelegateWithExtentAndRatio gridDelegate;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeActive = TickerMode.of(context) && ModalRoute.of(context)?.isCurrent != false;
    _syncWindow();
    if (!_routeActive) {
      _refreshToken++;
      _endScroll();
    }
    final scaler = MediaQuery.textScalerOf(context);
    gridDelegate = SliverGridDelegateWithExtentAndRatio(
      mainAxisSpacing: 12,
      crossAxisSpacing: 11,
      maxCrossAxisExtent: pixelCardWidth(Pref.recommendCardWidth, scaler.scale(15)),
      childAspectRatio: Style.aspectRatio16x9,
      mainAxisExtent: pixelCardTextHeight(scaler.scale),
    );
  }

  Widget _buildBody(
    ColorScheme colorScheme,
    LoadingState<List<dynamic>?> loadingState,
    double width,
  ) {
    final lastRefreshAt = controller.lastRefreshAt;
    final unlimited = Pref.rcmdLoadLimit == 0;
    final batch = loadingState.dataOrNull;
    if (!identical(_batch, batch)) {
      _cards.clear();
      _batch = batch;
      _window.wake();
    }
    return switch (loadingState) {
      Loading() => _buildSkeleton,
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? SliverGrid.builder(
                gridDelegate: gridDelegate,
                addAutomaticKeepAlives: false,
                itemBuilder: (context, index) {
                  if (index == response.length - (lastRefreshAt == null ? 1 : 0) && unlimited) {
                    controller.onLoadMore();
                  }
                  if (lastRefreshAt != null) {
                    if (lastRefreshAt == index) {
                      return GestureDetector(
                        onTap: () => controller
                          ..animateToTop()
                          ..onRefresh(),
                        child: Card(
                          child: Container(
                            alignment: Alignment.center,
                            padding: const .symmetric(horizontal: 10),
                            child: Text(
                              '上次看到这里\n点击刷新',
                              textAlign: .center,
                              style: TextStyle(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      );
                    }
                      return _card(response[index > lastRefreshAt ? index - 1 : index], width);
                  }
                    return _card(response[index], width);
                },
                itemCount: lastRefreshAt != null
                    ? response.length + 1
                    : response.length,
              )
            : HttpError(onReload: controller.onReload),
      Error(:final errMsg) => HttpError(
        errMsg: errMsg,
        onReload: controller.onReload,
      ),
    };
  }

  Widget get _buildSkeleton => SliverGrid(
    gridDelegate: gridDelegate,
    delegate: const SliverSingleChildDelegate(
      count: 10,
      child: VideoCardVSkeleton(feed: true),
    ),
  );
}
