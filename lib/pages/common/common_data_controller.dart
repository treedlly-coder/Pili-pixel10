import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/common/common_controller.dart';
import 'package:get/get.dart';

abstract class CommonDataController<R, T> extends CommonController<R, T> {
  @override
  Rx<LoadingState<T>> loadingState = LoadingState<T>.loading().obs;
  int _revision = 0;

  @override
  Future<void> queryData([bool isRefresh = true]) async {
    if (isClosed || isLoading) return;
    final revision = ++_revision;
    isLoading = true;
    try {
      final res = await customGetData();
      if (isClosed || revision != _revision) return;
      if (res is Success<R>) {
        if (!customHandleResponse(isRefresh, res)) {
          loadingState.value = res as LoadingState<T>;
        }
      } else if (isRefresh && !handleError(res is Error ? res.errMsg : null)) {
        loadingState.value = res as Error;
      }
    } catch (error) {
      if (error is AssertionError) rethrow;
      if (revision == _revision && !isClosed && isRefresh) {
        loadingState.value = const Error('加载失败，请重试');
      }
    } finally {
      if (revision == _revision) isLoading = false;
    }
  }

  void invalidateDataRequest() {
    _revision++;
    isLoading = false;
  }

  @override
  Future<void> onReload() {
    invalidateDataRequest();
    loadingState.value = LoadingState<T>.loading();
    return super.onReload();
  }
}
