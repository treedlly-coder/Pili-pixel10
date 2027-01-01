import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/msg.dart';
import 'package:PiliPlus/models_new/msg/msg_like/data.dart';
import 'package:PiliPlus/models_new/msg/msg_like/item.dart';
import 'package:PiliPlus/pages/common/common_data_controller.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

class LikeMeController
    extends
        CommonDataController<
          MsgLikeData,
          Pair<List<MsgLikeItem>, List<MsgLikeItem>>
        > {
  int? cursor;
  int? cursorTime;

  bool isEnd = false;

  @override
  void onInit() {
    super.onInit();
    queryData();
  }

  @override
  Future<void> queryData([bool isRefresh = true]) {
    if (!isRefresh && isEnd) {
      return Future.syncValue(null);
    }
    return super.queryData(isRefresh);
  }

  @override
  bool customHandleResponse(bool isRefresh, Success<MsgLikeData> response) {
    MsgLikeData data = response.response;
    cursor = data.total?.cursor?.id;
    cursorTime = data.total?.cursor?.time;
    isEnd = data.total?.cursor?.isEnd == true ||
        data.total?.items?.isNotEmpty != true ||
        (cursor == null && cursorTime == null);
    List<MsgLikeItem> latest = data.latest?.items ?? <MsgLikeItem>[];
    List<MsgLikeItem> total = data.total?.items ?? <MsgLikeItem>[];
    if (!isRefresh) {
      if (loadingState.value case Success(:final response)) {
        latest.insertAll(0, response.first);
        total.insertAll(0, response.second);
      }
    }
    loadingState.value = Success(Pair(first: latest, second: total));
    return true;
  }

  @override
  Future<void> onRefresh() {
    if (isLoading) invalidateDataRequest();
    isEnd = false;
    cursor = null;
    cursorTime = null;
    return super.onRefresh();
  }

  @override
  Future<LoadingState<MsgLikeData>> customGetData() =>
      MsgHttp.msgFeedLikeMe(cursor: cursor, cursorTime: cursorTime);

  Future<void> onRemove(dynamic id, int index, bool isLatest) async {
    try {
      final res = await MsgHttp.delMsgfeed(0, id);
      if (isClosed) return;
      if (res.isSuccess) {
        final pair = loadingState.value.dataOrNull;
        if (pair == null || id == null) return;
        final list = isLatest ? pair.first : pair.second;
        final at = index >= 0 && index < list.length && list[index].id == id
            ? index
            : list.indexWhere((item) => item.id == id);
        if (at < 0) return;
        list.removeAt(at);
        loadingState.refresh();
        SmartDialog.showToast('删除成功');
      } else {
        res.toast();
      }
    } catch (_) {}
  }

  Future<void> onSetNotice(MsgLikeItem item, bool isNotice) async {
    final id = item.id;
    if (isClosed || id == null) return;
    final noticeState = isNotice ? 1 : 0;
    final res = await MsgHttp.msgSetNotice(
      id: id,
      noticeState: noticeState,
    );
    if (isClosed) return;
    final rows = loadingState.value.dataOrNull;
    if (rows == null || !(rows.first.contains(item) || rows.second.contains(item))) return;
    if (res.isSuccess) {
      item.noticeState = noticeState;
      loadingState.refresh();
      SmartDialog.showToast('设置成功');
    } else {
      res.toast();
    }
  }
}
