import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart' as api;
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/home_tab_type.dart';
import 'package:PiliPlus/models/search/suggest.dart';
import 'package:PiliPlus/pages/common/common_data_controller.dart';
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/pages/common/search/common_search_controller.dart';
import 'package:PiliPlus/utils/account_request.dart';
import 'package:PiliPlus/utils/launch_settings.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';

class _List extends CommonListController<List<int>, int> {
  final requests = <Completer<api.LoadingState<List<int>>>>[];

  @override
  Future<api.LoadingState<List<int>>> customGetData() {
    final request = Completer<api.LoadingState<List<int>>>();
    requests.add(request);
    return request.future;
  }
}

class _Search extends CommonSearchController<List<int>, int> {
  final requests = <Completer<api.LoadingState<List<int>>>>[];
  final terms = <String>[];

  @override
  Future<api.LoadingState<List<int>>> customGetData() {
    terms.add(submittedKeyword);
    final request = Completer<api.LoadingState<List<int>>>();
    requests.add(request);
    return request.future;
  }
}

class _Data extends CommonDataController<int, int> {
  final requests = <Completer<api.LoadingState<int>>>[];

  @override
  Future<api.LoadingState<int>> customGetData() {
    final request = Completer<api.LoadingState<int>>();
    requests.add(request);
    return request.future;
  }
}

Map<String, Object> _repairs(Map<String, Object?> values) =>
    launchSettingRepairs(values.containsKey, (key) => values[key]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('search discards older terms and paginates the submitted query', () async {
    final c = _Search();
    addTearDown(c.onClose);
    c.editController.text = 'A';
    final first = c.onRefresh();
    c.editController.text = 'B';
    final second = c.onRefresh();
    c.requests.last.complete(api.Success([2]));
    await second;
    c.requests.first.complete(api.Success([1]));
    await first;
    expect(c.loadingState.value.data, [2]);
    c.editController.text = 'C';
    final more = c.onLoadMore();
    c.onClear();
    c.requests.last.complete(api.Success([3]));
    await more;
    expect(c.terms, ['A', 'B', 'B']);
    expect(c.loadingState.value.data, [2]);
  });

  test('a refresh supersedes an outstanding append without losing the lock', () async {
    final c = _List();
    addTearDown(c.onClose);
    c.loadingState.value = api.Success(<int>[1]);
    final old = c.onLoadMore();
    final fresh = c.onRefresh();
    c.requests.first.complete(api.Success([2]));
    await old;
    expect(c.loadingState.value.data, [1]);
    expect(c.isLoading, isTrue);
    expect(c.page, 1);
    c.requests.last.complete(api.Success([3]));
    await fresh;
    expect(c.loadingState.value.data, [3]);
    expect(c.page, 2);
    expect(c.isLoading, isFalse);
  });

  test('reload replaces the list even when the old request fails later', () async {
    final c = _List();
    addTearDown(c.onClose);
    final old = c.onRefresh();
    final fresh = c.onReload();
    c.requests.last.complete(api.Success([8]));
    await fresh;
    c.requests.first.completeError(const FormatException());
    await old;
    expect(c.loadingState.value.data, [8]);
    expect(c.isLoading, isFalse);
  });

  test('failed list can retry and append to an empty cache', () async {
    final c = _List();
    addTearDown(c.onClose);
    final failed = c.onRefresh();
    c.requests.first.completeError(const FormatException());
    await failed;
    expect(c.loadingState.value, isA<api.Error>());
    expect(c.isLoading, isFalse);
    c.loadingState.value = const api.Success<List<int>?>(null);
    final retry = c.onLoadMore();
    c.requests.last.complete(api.Success([4]));
    await retry;
    expect(c.loadingState.value.data, [4]);
    expect(c.page, 2);
  });

  test('a single item can retry an exception and reject a late completion', () async {
    final c = _Data();
    addTearDown(c.onClose);
    final failed = c.onRefresh();
    c.requests.first.completeError(const FormatException());
    await failed;
    expect(c.loadingState.value, isA<api.Error>());
    expect(c.isLoading, isFalse);
    final retry = c.onRefresh();
    final fresh = c.onReload();
    c.requests[1].complete(const api.Success(6));
    await retry;
    expect(c.isLoading, isTrue);
    c.requests.last.complete(const api.Success(7));
    await fresh;
    expect(c.loadingState.value.data, 7);
    expect(c.isLoading, isFalse);
  });

  test('settings keep valid order and an intentional empty unread selection', () {
    final repaired = _repairs({
      SettingBoxKey.navBarSort: [2, -1, 2, '0', 1, 99],
      SettingBoxKey.tabBarSort: <int>[],
      SettingBoxKey.msgUnReadTypeV2: <int>[],
      SettingBoxKey.defaultDynamicType: 4,
      SettingBoxKey.uiScale: 1,
    });
    expect(repaired[SettingBoxKey.defaultDynamicType], 0);
    expect(repaired[SettingBoxKey.navBarSort], [2, 1]);
    expect(repaired[SettingBoxKey.tabBarSort],
        List.generate(HomeTabType.values.length, (i) => i));
    expect(repaired.containsKey(SettingBoxKey.msgUnReadTypeV2), isFalse);
    expect(repaired[SettingBoxKey.uiScale], isA<double>());
    for (final invalid in [0, double.nan, '1.7']) {
      expect(_repairs({SettingBoxKey.uiScale: invalid})[SettingBoxKey.uiScale], 1.0);
    }
    expect(_repairs({
      SettingBoxKey.navBarSort: [2, 0],
      SettingBoxKey.tabBarSort: [0],
      SettingBoxKey.uiScale: 1.1,
    }), isEmpty);
  });

  test('malformed cache data is rejected before the first write', () {
    for (final invalid in [
      {'historyPause': 'no'},
      {'blackMids': [3, 'other']},
    ]) {
      expect(() => GStorage.decodeLocalSettings(invalid), throwsFormatException);
    }
    expect(GStorage.decodeLocalSettings({
      'blackMids': [3, 3, 5], 'historyPause': false, 'unrelated': 42,
    }), {'blackMids': {3, 5}, 'historyPause': false});
  });

  test('account changes and newer requests supersede badge queries', () {
    var owner = Object();
    final requests = AccountRequest();
    final first = requests.begin(() => owner);
    final second = requests.begin(() => owner);
    expect(first(), isFalse);
    expect(second(), isTrue);
    owner = Object();
    expect(second(), isFalse);
    final third = requests.begin(() => owner);
    requests.cancel();
    expect(third(), isFalse);
  });

  test('re-login preserves only previously assigned roles', () {
    expect(assignedRoles(5, (role) => role == AccountType.main ? 5 : 7),
        {AccountType.main});
    expect(assignedRoles(0, (role) => 0), isEmpty);
    expect(assignedRoles(9, (role) => 4), isEmpty);
  });

  test('suggestions tolerate absent, partial and malformed tags', () {
    expect(SearchSuggestModel.fromJson({'tag': 4}).tag, isNull);
    final result = SearchSuggestModel.fromJson({
      'tag': [null, 'bad', {'term': 'text'}, {'term': 5, 'name': 'label'}],
    });
    expect(result.tag!.map((item) => item.textRich), ['text', 'label']);
  });
}
