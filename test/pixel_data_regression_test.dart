import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/history/data.dart';
import 'package:PiliPlus/models_new/history/history.dart' as model;
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/pages/history/controller.dart';
import 'package:PiliPlus/pages/history/removal.dart';
import 'package:PiliPlus/utils/confirmed_removal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

class _History extends HistoryController {
  _History() : super('archive');

  // Keep the test independent of Get.put, Hive and network accounts.
  @override
  final RxInt rxCount = 0.obs;
  @override
  final RxBool enableMultiSelect = false.obs;
  final requests = <Completer<LoadingState<HistoryData>>>[];

  @override
  Future<LoadingState<HistoryData>> customGetData() {
    final request = Completer<LoadingState<HistoryData>>();
    requests.add(request);
    return request.future;
  }
}

HistoryItemModel _item(int kid, [String business = 'archive']) =>
    HistoryItemModel(
      history: model.History(oid: kid, business: business),
      kid: kid,
      viewAt: 100 + kid,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _History controller;
  late int removed;

  void confirm(Set<String> keys) {
    controller.removeConfirmed(
      keys,
      historyKey,
      updateCount: (n) => removed += n,
    );
  }

  setUp(() {
    controller = _History()..isEnd = true;
    removed = 0;
  });

  tearDown(() => controller.onClose());

  test('a single removal also clears surviving checkmarks', () {
    final keep = _item(1)..checked = true;
    controller.loadingState.value = Success([keep, _item(2)]);
    controller.enableMultiSelect.value = true;
    controller.rxCount.value = 1;
    confirm({'archive_2'});
    expect(keep.checked, isFalse);
    expect(controller.rxCount.value, 0);
    expect(controller.enableMultiSelect.value, isFalse);
  });

  test('confirmation after reorder uses business and ID, not row index', () {
    controller.loadingState.value = Success([_item(1), _item(2)]);
    final request = {historyKey(controller.loadingState.value.data!.first)!};
    final other = _item(1, 'live');
    final keep = _item(2);
    controller.loadingState.value = Success([keep, other, _item(1)]);
    confirm(request);
    expect(controller.loadingState.value.data, [keep, other]);
    expect(removed, 1);
    confirm(request);
    expect(controller.loadingState.value.data, [keep, other]);
    expect(removed, 1);
  });

  test('a stale bulk delete cannot clear an unrelated list of equal length', () {
    final rows = [_item(7), _item(8)];
    controller.loadingState.value = Success(rows);
    confirm({'archive_1', 'archive_2'});
    expect(rows.map((e) => e.kid), [7, 8]);
    expect(removed, 0);
  });

  test('overlapping pages remove duplicate rows but decrement each key once', () {
    controller.loadingState.value = Success([_item(3), _item(3), _item(4)]);
    confirm({'archive_3', 'archive_5'});
    expect(controller.loadingState.value.data!.single.kid, 4);
    expect(removed, 1);
  });

  test('a pending or cleared list ignores old delete confirmations', () {
    confirm({'archive_1'});
    expect(controller.selectedRows, isEmpty);
    controller.clearRows();
    expect(controller.selectedRows, isEmpty);
    confirm({'archive_1'});
    expect(removed, 0);
    expect(controller.loadingState.value.data, isNull);
  });

  test('clearing during pagination invalidates the cursor and stale page', () async {
    controller
      ..isEnd = false
      ..max = 3
      ..viewAt = 103
      ..page = 2
      ..loadingState.value = Success([_item(3)]);
    final pending = controller.onLoadMore();
    controller.clearRows();
    expect(controller.isLoading, isFalse);
    expect(controller.isEnd, isTrue);
    expect(controller.max, isNull);
    expect(controller.viewAt, isNull);
    expect(controller.page, 1);
    final fresh = controller.onRefresh();
    expect(controller.requests, hasLength(2));
    controller.requests.first.complete(Success(HistoryData(list: [_item(4)])));
    await pending;
    expect(controller.loadingState.value.data, isNull);
    expect(controller.isLoading, isTrue);
    expect(controller.max, isNull);
    controller.requests.last.complete(Success(HistoryData(list: [_item(9)])));
    await fresh;
    expect(controller.loadingState.value.data!.single.kid, 9);
    expect(controller.max, 9);
    expect(controller.viewAt, 109);
    expect(controller.page, 2);
    expect(controller.isLoading, isFalse);
  });
}
