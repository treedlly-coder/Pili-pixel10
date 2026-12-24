import 'package:PiliPlus/plugin/pl_player/pixel_engine.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/common/skeleton/video_card_v.dart';
import 'package:PiliPlus/common/sliver_single_child_delegate.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_v.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/rcmd/controller.dart';
import 'package:PiliPlus/pages/home/home_preview_scope.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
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
  bool _scrolling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didHaveMemoryPressure() => _cards.clear();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _endScroll();
    _cards.clear();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      _endScroll();
      if (PixelRuntime.enabled) _cards.clear();
    }
  }

  void _endScroll() {
    if (!_scrolling) return;
    _scrolling = false;
    PixelRuntime.scroll(false);
    if (mounted && _batch?.isNotEmpty == true) _scheduleEngine();
  }

  bool _trackScroll(ScrollNotification notification) {
    if (notification.depth != 0 || !PixelRuntime.enabled) return false;
    if (notification is ScrollStartNotification && !_scrolling) {
      _scrolling = true;
      PixelRuntime.scroll(true, View.of(context));
    } else if (notification is ScrollUpdateNotification && _scrolling) {
      PixelRuntime.scrollFrame(View.of(context));
    } else if (notification is ScrollEndNotification && _scrolling) {
      _endScroll();
    }
    return false;
  }

  // Keep only a small number of immutable widget configurations across
  // pagination. Never capture an index that shifts after a dismissal.
  VideoCardV _card(BaseRcmdVideoItemModel item, double width) {
    final hit = _cards[item];
    if (hit != null && hit.tileWidth == width) return hit;
    if (_cards.length >= 36) _cards.remove(_cards.keys.first);
    return _cards[item] = VideoCardV(
      tileWidth: width,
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
      },
    );
  }

  final controller = Get.put(RcmdController());

  int _refreshToken = 0;

  Future<void> _refreshWithFeedback() async {
    final token = ++_refreshToken;
    final before = controller.refreshRevision;
    await controller.onRefresh();
    if (!mounted || controller.isClosed || token != _refreshToken ||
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
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = gridDelegate.tileWidth(constraints.maxWidth);
              return CustomScrollView(
                controller: controller.scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const .only(top: Style.cardSpace, bottom: 100),
                    sliver: Obx(
                      () => _buildBody(colorScheme, controller.loadingState.value, width),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    if (PlatformUtils.isDesktop && Pref.showRefreshFAB) {
      return ScaffoldLayout(
        body: child,
        fab: Padding(
          padding: const .only(
            right: kFloatingActionButtonMargin,
            bottom: 80 + kFloatingActionButtonMargin,
          ),
          child: FloatingActionButton(
            tooltip: '刷新',
            onPressed: controller.toTopAndRefresh,
            backgroundColor: colorScheme.secondaryContainer,
            foregroundColor: colorScheme.onSecondaryContainer,
            child: const Icon(Icons.refresh),
          ),
        ),
      );
    }
    return child;
  }

  late final gridDelegate = SliverGridDelegateWithExtentAndRatio(
    mainAxisSpacing: Style.cardSpace,
    crossAxisSpacing: Style.cardSpace,
    maxCrossAxisExtent: Pref.recommendCardWidth,
    childAspectRatio: Style.aspectRatio,
    mainAxisExtent: MediaQuery.textScalerOf(context).scale(90),
  );

  void _scheduleEngine() {
    if (!PixelRuntime.enabled) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || PixelRuntime.visibleMs == null || HomePreviewScope.of(context)) return;
      PixelEngine.instance.afterFeed(() =>
          mounted && !_scrolling && TickerMode.of(context) &&
          ModalRoute.of(context)?.isCurrent == true && PlPlayerController.instance == null);
    });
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
      if (batch?.isNotEmpty == true) _scheduleEngine();
    }
    return switch (loadingState) {
      Loading() => _buildSkeleton,
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? SliverGrid.builder(
                gridDelegate: gridDelegate,
                addAutomaticKeepAlives: false,
                itemBuilder: (context, index) {
                  if (index == response.length - 1 && unlimited) {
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
      child: VideoCardVSkeleton(),
    ),
  );
}
