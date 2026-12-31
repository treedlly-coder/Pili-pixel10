import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/common/common_controller.dart';
import 'package:get/get.dart';

abstract class CommonListController<R, T> extends CommonController<R, T> {
  int page = 1;
  bool isEnd = false;
  bool get endIfNullOrEmpty => true;
  bool get hasFooter => false;

  @override
  Rx<LoadingState<List<T>?>> loadingState =
      LoadingState<List<T>?>.loading().obs;

  void handleListResponse(List<T> dataList) {}

  List<T>? getDataList(R response) {
    return response as List<T>?;
  }

  void checkIsEnd(int length) {}

  Object? _pending;
  bool _appending = false;

  /// Called when a destructive action or account switch replaces this list.
  /// An older request can neither publish its data nor unlock the new request.
  void invalidatePending() {
    _pending = null;
    _appending = false;
    isLoading = false;
  }

  @override
  Future<void> queryData([bool isRefresh = true]) async {
    if (isClosed || isLoading || (!isRefresh && isEnd)) return;
    final request = _pending = Object();
    _appending = !isRefresh;
    isLoading = true;
    try {
      final res = await customGetData();
      if (isClosed || request != _pending) return;
      if (res case Success(:final response)) {
        if (!customHandleResponse(isRefresh, res)) {
          final dataList = getDataList(response);
          if (dataList == null || dataList.isEmpty) {
            if (endIfNullOrEmpty) isEnd = true;
            if (isRefresh) {
              loadingState.value = Success(dataList);
            } else if (hasFooter) {
              loadingState.refresh();
            }
            return;
          }
          handleListResponse(dataList);
          if (isRefresh) {
            checkIsEnd(dataList.length);
            loadingState.value = Success(dataList);
          } else if (loadingState.value case Success(:final response)) {
            if (response == null || response.isEmpty) {
              checkIsEnd(dataList.length);
              loadingState.value = Success(dataList);
            } else {
              response.addAll(dataList);
              checkIsEnd(response.length);
              loadingState.refresh();
            }
          }
        }
        page++;
      } else if (isRefresh && !handleError(res is Error ? res.errMsg : null)) {
        loadingState.value = res as Error;
      }
    } catch (error) {
      if (error is AssertionError) rethrow;
      if (request == _pending && !isClosed && isRefresh) {
        loadingState.value = const Error('加载失败，请重试');
      }
    } finally {
      if (request == _pending) invalidatePending();
    }
  }

  @override
  Future<void> onRefresh() {
    if (_appending) invalidatePending();
    page = 1;
    isEnd = false;
    return super.onRefresh();
  }

  @override
  Future<void> onReload() {
    // Do not reset a subclass with its own loader (e.g. recommendations).
    if (_pending != null) invalidatePending();
    loadingState.value = LoadingState<List<T>?>.loading();
    return super.onReload();
  }
}
