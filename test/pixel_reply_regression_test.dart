import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show MainListReply, ReplyInfo;
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/msg/msg_like/cursor.dart';
import 'package:PiliPlus/models_new/msg/msg_like/data.dart';
import 'package:PiliPlus/models_new/msg/msg_like/item.dart';
import 'package:PiliPlus/models_new/msg/msg_like/total.dart';
import 'package:PiliPlus/pages/main_reply/controller.dart';
import 'package:PiliPlus/pages/msg_feed_top/like_me/controller.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter_test/flutter_test.dart';

class _Likes extends LikeMeController {
  final requests = <int?>[];

  @override
  Future<LoadingState<MsgLikeData>> customGetData() async {
    requests.add(cursor);
    final id = requests.length;
    return Success(
      MsgLikeData(
        total: Total(
          cursor: Cursor(id: id, time: id, isEnd: id != 2),
          items: [MsgLikeItem(id: id)],
        ),
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('posting after removing the only pinned reply starts at zero', () {
    final controller = MainReplyController();
    final pinned = ReplyInfo(id: Int64(1));
    final page = MainListReply(upTop: pinned);
    controller.customHandleResponse(true, Success(page));
    controller.loadingState.value = Success(page.replies);
    controller.count.value = 1;
    controller.onRemove(0, pinned, null);
    final next = ReplyInfo(id: Int64(2));
    controller.insertRootReply(page.replies, next);
    expect(page.replies.single, same(next));
    expect(controller.count.value, 0);
  });

  test('pin, unpin and delayed deletion target the current reply', () {
    final controller = MainReplyController();
    final first = ReplyInfo(id: Int64(1));
    final second = ReplyInfo(id: Int64(2));
    final list = [first, second];
    controller.loadingState.value = Success(list);
    controller.count.value = 2;
    controller.updatePinnedReply(second, 1, true);
    final third = ReplyInfo(id: Int64(3));
    controller.insertRootReply(list, third);
    expect(list, [second, third, first]);
    controller.onRemove(0, first, null);
    controller.onRemove(0, first, null);
    expect(list, [second, third]);
    expect(controller.count.value, 1);
    controller.updatePinnedReply(second, 1, false);
    final fourth = ReplyInfo(id: Int64(4));
    controller.insertRootReply(list, fourth);
    expect(list, [fourth, second, third]);
  });

  test('a fresh likes page reopens pagination after reaching the end', () async {
    final likes = _Likes();
    await likes.onRefresh();
    await likes.onLoadMore();
    expect(likes.requests, [null]);
    await likes.onRefresh();
    await likes.onLoadMore();
    expect(likes.requests, [null, null, 2]);
    expect(likes.loadingState.value.data.second.map((e) => e.id), [2, 3]);
    expect(likes.isEnd, isTrue);
  });
}
