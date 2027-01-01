import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:PiliPlus/utils/pixel_policy.dart';
import 'package:PiliPlus/utils/pixel_guard.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:get/get.dart' show Rx;

enum FeedRetry { none, refresh, append }

typedef _RcmdBatchContext = ({
  Account account,
  int feedGeneration,
  List<RcmdSource> sources,
  List<Object?> filters,
});

class RcmdController extends CommonListController<
    List<BaseRcmdVideoItemModel>, BaseRcmdVideoItemModel> {
  late bool enableSaveLastData = Pref.enableSaveLastData;
  List<RcmdSource> rcmdSources = Pref.rcmdSources;
  int _refreshRevision = 0;
  int get refreshRevision => _refreshRevision;
  int? lastRefreshAt;
  late bool savedRcmdTip = Pref.savedRcmdTip;

  final _sourcePages = <RcmdSource, int>{};
  final _pendingVideos = <BaseRcmdVideoItemModel>[];
  DateTime? _pendingFetchedAt;
  _RcmdBatchContext? _batchContext;
  static const _pendingMaxAge = Duration(minutes: 30);
  double _lastScrollOffset = 0;
  bool _replaceOnNextBatch = false;
  final retry = Rx<FeedRetry>(FeedRetry.none);
  bool _waitingFirstFrame = false;
  bool _activeRefresh = false;
  CancelToken? _network;
  bool _showingSnapshot = false;
  bool _manualRefresh = false;
  Future<void>? _loadingFuture;
  int _generation = 0;
  final _snapshots = FeedSnapshotQueue();

  @override
  bool get isEnd => false;

  @override
  void onInit() {
    super.onInit();
    scrollController.addListener(_loadMoreOnScroll);
    page = 0;
    Accounts.feedChanges.addListener(_accountChanged);
    if (PixelRuntime.enabled && rcmdSources.length == 1 &&
        rcmdSources.first == RcmdSource.app) {
      final cached = VideoHttp.cachedHome();
      if (cached.isNotEmpty) {
        _batchContext = _readBatchContext();
        _showingSnapshot = true;
        final limit = Pref.rcmdLoadLimit;
        final List<BaseRcmdVideoItemModel> cards = [
          ...(limit > 0 ? cached.take(limit) : cached),
        ];
        loadingState.value = Success(cards);
        PixelRuntime.displayed(cached: true, current: () =>
            !isClosed && _showingSnapshot && identical(loadingState.value.dataOrNull, cards));
        // Paint the validated cards before doing request signing and setup.
        // A cache-sized grid can hit its last tile in this same frame.
        _waitingFirstFrame = true;
        PixelRuntime.afterFrame(() {
          if (!isClosed && _waitingFirstFrame) queryData();
        });
        return;
      }
    } else if (PixelRuntime.enabled) {
      PixelRuntime.cacheRead = '非单一 App 源';
    }
    queryData();
  }

  void _accountChanged() {
    if (!isClosed) queryData();
  }

  @override
  void onClose() {
    Accounts.feedChanges.removeListener(_accountChanged);
    _abandonBatch();
    super.onClose();
  }

  void _abandonBatch() {
    _generation++;
    _snapshots.invalidate();
    _network?.cancel();
    _network = null;
    _loadingFuture = null;
    isLoading = false;
    _waitingFirstFrame = false;
    _manualRefresh = false;
  }

  @override
  Future<void> onLoadMore() {
    if (_waitingFirstFrame || retry.value != FeedRetry.none) {
      return Future.value();
    }
    return queryData(false);
  }

  Future<void> retryVisibleFeed() => retry.value == FeedRetry.append
      ? queryData(false) : onRefresh();

  void _loadMoreOnScroll() {
    if (scrollController.positions.length != 1) return;
    final position = scrollController.position;
    final movingDown = position.pixels > _lastScrollOffset;
    _lastScrollOffset = position.pixels;
    if (movingDown && !isLoading && position.extentBefore > 0 &&
        position.extentAfter < 200 && Pref.rcmdLoadLimit > 0) {
      onLoadMore();
    }
  }

  Future<LoadingState<List<BaseRcmdVideoItemModel>>> _fetch(
    RcmdSource source,
    int freshIdx,
    CancelToken cancelToken,
    void Function(void Function())? stageSnapshot,
    FeedMeasurement? timing,
  ) async {
    try {
      return await switch (source) {
        RcmdSource.app => VideoHttp.rcmdVideoListApp(
          freshIdx: freshIdx, stageSnapshot: stageSnapshot, timing: timing,
          cancelToken: cancelToken,
        ),
        RcmdSource.web => VideoHttp.rcmdVideoList(
          freshIdx: freshIdx, ps: 20, cancelToken: cancelToken,
        ),
        RcmdSource.desktop => VideoHttp.rcmdVideoList(
          freshIdx: freshIdx, ps: 30, desktop: true, cancelToken: cancelToken,
        ),
      };
    } catch (_) {
      return const Error('推荐请求失败，请重试');
    }
  }

  @override
  Future<LoadingState<List<BaseRcmdVideoItemModel>>> customGetData({
    void Function(void Function())? stageSnapshot,
    FeedMeasurement? timing,
  }) async {
    final generation = _generation;
    final sources = List<RcmdSource>.of(rcmdSources);
    final cancel = _network = CancelToken();
    var timedOut = false;
    final results = await Future.wait([
      for (final source in sources)
        _fetch(source, _sourcePages[source] ?? 0, cancel, stageSnapshot, timing)
            .timeout(const Duration(seconds: 10), onTimeout: () {
          timedOut = true;
          return const Error('推荐加载超时，请重试');
        }),
    ]);
    if (timedOut) cancel.cancel();
    if (isClosed || generation != _generation) return const Success([]);

    final lists = <List<BaseRcmdVideoItemModel>>[];
    Error? error;
    for (var i = 0; i < results.length; i++) {
      switch (results[i]) {
        case Success(:final response):
          lists.add(response);
          _sourcePages[sources[i]] = (_sourcePages[sources[i]] ?? 0) + 1;
        case Error failure:
          error = failure;
          logger.w('${sources[i].label}推荐获取失败: $failure');
        default:
      }
    }
    if (lists.isEmpty) return error ?? const Error('推荐获取失败');
    if (sources.length == 1) return Success(lists.single);

    final seen = <String>{};
    final merged = <BaseRcmdVideoItemModel>[];
    for (var index = 0; lists.any((list) => index < list.length); index++) {
      for (final list in lists) {
        if (index >= list.length) continue;
        final item = list[index];
        final key = item.aid != null ? 'av${item.aid}' : item.bvid;
        if (key == null || seen.add(key)) merged.add(item);
      }
    }
    return Success(merged);
  }

  _RcmdBatchContext _readBatchContext() => (
    account: Accounts.get(.recommend),
    feedGeneration: Accounts.feedGeneration,
    sources: List<RcmdSource>.of(rcmdSources),
    filters: <Object?>[
      Pref.banWordForRecommend,
      Pref.banWordForRecommendUpName,
      Pref.banWordForZone,
      Pref.minDurationForRcmd,
      Pref.minPlayForRcmd,
      Pref.minLikeRatioForRecommend,
      Pref.exemptFilterForFollowed,
      Pref.removeBlockedRcmd,
      Set<int>.of(Pref.blackMids),
      Pref.whitelistMids.keys.toSet(),
      Pref.recommendBlockedMids.keys.toSet(),
    ],
  );

  bool _hasBatchContextChanged(_RcmdBatchContext context) {
    final previous = _batchContext;
    const equality = DeepCollectionEquality();
    return previous == null || !identical(previous.account, context.account) ||
        previous.feedGeneration != context.feedGeneration ||
        !equality.equals(previous.sources, context.sources) ||
        !equality.equals(previous.filters, context.filters);
  }

  void _invalidateBatchContext(_RcmdBatchContext context) {
    _abandonBatch();
    _batchContext = context;
    _pendingVideos.clear();
    _pendingFetchedAt = null;
    _sourcePages.clear();
    if (retry.value != FeedRetry.none) retry.value = FeedRetry.none;
    page = 0;
    lastRefreshAt = null;
    _replaceOnNextBatch = true;
    _showingSnapshot = false;
    loadingState.value = LoadingState<List<BaseRcmdVideoItemModel>?>.loading();
  }

  @override
  Future<void> queryData([bool isRefresh = true]) {
    if (isClosed) return Future.value();
    _waitingFirstFrame = false;
    final context = _readBatchContext();
    if (_hasBatchContextChanged(context)) _invalidateBatchContext(context);
    if (_loadingFuture != null) {
      // A pending append must never become page one on a manual refresh.
      if (!isRefresh || _activeRefresh) return _loadingFuture!;
      _abandonBatch();
      _manualRefresh = true;
    }
    if (retry.value != FeedRetry.none) retry.value = FeedRetry.none;
    return _loadingFuture = _loadBatch(isRefresh);
  }

  Future<void> _loadBatch(bool isRefresh) async {
    if (replaceFeed(snapshot: _showingSnapshot, invalidated: _replaceOnNextBatch,
        hasItems: loadingState.value is Success<List<BaseRcmdVideoItemModel>?>)) {
      isRefresh = true;
    }
    final generation = _generation;
    _activeRefresh = isRefresh;
    final previousPages = isRefresh ? Map.of(_sourcePages) : null;
    isLoading = true;
    try {
      if (_pendingFetchedAt != null &&
          DateTime.now().difference(_pendingFetchedAt!) >= _pendingMaxAge) {
        _pendingVideos.clear();
        _pendingFetchedAt = null;
      }
      final usePending = _pendingVideos.isNotEmpty;
      if (isRefresh) {
        if (!usePending) _sourcePages.clear();
      }
      // 缓存也异步交付，避免列表构建时触发加载更多并立即修改响应式列表。
      // Only the single App feed reads a snapshot. Allocate before dispatch,
      // keep it local to this batch and never publish from a discarded response.
      void Function()? pendingWrite;
      final capture = !usePending && PixelRuntime.enabled &&
          rcmdSources.length == 1 && rcmdSources.first == RcmdSource.app &&
          (_sourcePages[RcmdSource.app] ?? 0) == 0;
      final timing = capture && PixelRuntime.visibleMs == null ? FeedMeasurement() : null;
      final res = await (usePending
          ? Future.value(Success(_pendingVideos))
          : customGetData(
              timing: timing,
              stageSnapshot: capture
                  ? _snapshots.begin((write) => pendingWrite = write)
                  : null,
            ));
      if (isClosed || generation != _generation) return;
      final context = _readBatchContext();
      if (_hasBatchContextChanged(context)) {
        _invalidateBatchContext(context);
        return await queryData(isRefresh);
      }
      final haveVisible = loadingState.value.dataOrNull?.isNotEmpty == true;
      if (PixelPolicy.keepVisibleFeed(hasVisible: haveVisible,
          invalidated: _replaceOnNextBatch, count: res.dataOrNull?.length ?? 0)) {
        if (previousPages != null) {
          _sourcePages
            ..clear()
            ..addAll(previousPages);
        }
        retry.value = isRefresh ? FeedRetry.refresh : FeedRetry.append;
        return;
      }
      if (res case Success(:final response)) {
        if (!usePending) {
          _pendingVideos.addAll(response);
          _pendingFetchedAt = DateTime.now();
        }
        final limit = Pref.rcmdLoadLimit;
        final count = limit > 0 && limit < _pendingVideos.length
            ? limit : _pendingVideos.length;
        var items = _pendingVideos.sublist(0, count);
        _pendingVideos.removeRange(0, count);
        if (_pendingVideos.isEmpty) _pendingFetchedAt = null;
        if (isRefresh) {
          // Keep the visible prefix if the user already scrolled through
          // cached results. Manual refresh always replaces the snapshot.
          final shown = loadingState.value.dataOrNull;
          if (_showingSnapshot && shown != null && !_manualRefresh &&
              scrollController.positions.length == 1 && scrollController.offset > 0) {
            String? key(BaseRcmdVideoItemModel item) =>
                item.goto == 'av' ? (item.aid == null ? item.bvid : 'av${item.aid}') : null;
            final existing = shown.map(key).whereType<String>().toSet();
            _pendingVideos.removeWhere((item) => existing.contains(key(item)));
            items = PixelPolicy.joinFeed(shown, items, key);
          }
          if (count > 0) _refreshRevision++;
          int? nextRefreshAt;
          if (!_showingSnapshot && enableSaveLastData && !_replaceOnNextBatch) {
            if (loadingState.value case Success(:final response)) {
              if (response != null && response.isNotEmpty) {
                nextRefreshAt = savedRcmdTip ? items.length : null;
                items.addAll(response.length > 200 ? response.take(50) : response);
              }
            }
          }
          page = 0;
          lastRefreshAt = nextRefreshAt;
          _showingSnapshot = false;
          loadingState.value = Success(items);
          if (count > 0 && PixelRuntime.visibleMs == null) {
            PixelRuntime.displayed(timing: timing, current: () =>
                !isClosed && generation == _generation &&
                identical(loadingState.value.dataOrNull, items) &&
                !_hasBatchContextChanged(_readBatchContext()));
          }
          final write = pendingWrite;
          if (count > 0 && write != null) {
            PixelRuntime.afterFrame(() {
              if (!isClosed && generation == _generation &&
                  !_hasBatchContextChanged(_readBatchContext())) {
                write();
              }
            });
          }
        } else if (loadingState.value case Success(:final response)) {
          response?.addAll(items);
          loadingState.refresh();
        }
        _replaceOnNextBatch = false;
        page++;
      } else if (res case Error failure) {
        lastRefreshAt = null;
        loadingState.value = failure;
      }
    } finally {
      if (generation == _generation) {
        _network = null;
        _manualRefresh = false;
        isLoading = false;
        _loadingFuture = null;
      }
    }
  }

  @override
  Future<void> onRefresh() {
    _manualRefresh = true;
    return queryData();
  }

  Future<void> switchSources(List<RcmdSource> sources) {
    rcmdSources = List.of(sources);
    return onReload();
  }
}
