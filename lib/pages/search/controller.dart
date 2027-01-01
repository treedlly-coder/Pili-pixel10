import 'dart:async';

import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/models/search/suggest.dart';
import 'package:PiliPlus/models_new/search/search_rcmd/data.dart';
import 'package:PiliPlus/models_new/search/search_trending/data.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stream_transform/stream_transform.dart';

mixin DebounceStreamMixin<T> {
  final Duration duration = const Duration(milliseconds: 200);
  StreamController<T>? ctr;
  StreamSubscription<T>? _sub;
  void onValueChanged(T value);

  void subInit() {
    _sub = (ctr = StreamController<T>()).stream
        .debounce(duration, trailing: true)
        .listen(onValueChanged);
  }

  void subDispose() {
    _sub?.cancel();
    ctr?.close();
    _sub = null;
    ctr = null;
  }
}

abstract class DebounceStreamState<T extends StatefulWidget, S> extends State<T>
    with DebounceStreamMixin<S> {
  @override
  void dispose() {
    subDispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    subInit();
  }
}

/// A refresh can finish after a newer one, or after the section was disabled.
final class SearchSection<T> {
  final state = LoadingState<T>.loading().obs;
  int _generation = 0;

  Future<void> refresh(Future<LoadingState<T>> Function() fetch) async {
    final request = ++_generation;
    final LoadingState<T> result;
    try {
      result = await fetch();
    } catch (_) {
      if (request == _generation) state.value = const Error('加载失败，请重试');
      return;
    }
    if (request == _generation) state.value = result;
  }

  void invalidate() {
    _generation++;
  }
}

typedef SearchSuggestion = ({String term, String textRich});

List<SearchSuggestion> usableSuggestions(SearchSuggestModel? model) => [
  for (final item in model?.tag ?? const <SearchSuggestItem>[])
    if (item.term case final term? when term.trim().isNotEmpty)
      (term: term, textRich: item.textRich.isEmpty ? term : item.textRich),
];

class BaseSearchController extends GetxController {
  final historyList = List<String>.from(
    GStorage.historyWord.get('cacheList') ?? const <String>[],
  ).obs;

  final trending = SearchSection<SearchTrendingData>();
  bool _trendingRequested = false;

  void ensureTrending() {
    if (!_trendingRequested) queryTrendingList();
  }

  Future<void> queryTrendingList() {
    _trendingRequested = true;
    return trending.refresh(() => SearchHttp.searchTrending(limit: 10));
  }

  @override
  void onClose() {
    trending.invalidate();
    super.onClose();
  }
}

class SSearchController extends GetxController
    with DebounceStreamMixin<String> {
  SSearchController(this.tag);
  final String tag;

  final searchFocusNode = FocusNode();
  final controller = TextEditingController();
  final _baseCtr = Get.putOrFind(BaseSearchController.new);

  String? hintText;

  int initIndex = 0;

  // uid
  final RxBool showUidBtn = false.obs;

  // history
  RxList<String> get historyList => _baseCtr.historyList;

  // suggestion
  bool searchSuggestion = false;
  final searchSuggestList = <SearchSuggestion>[].obs;
  int _query = 0;
  int _submission = 0;

  // trending
  bool enableTrending = false;
  Rx<LoadingState<SearchTrendingData>> get trendingState =>
      _baseCtr.trending.state;

  // rcmd
  bool enableSearchRcmd = false;
  final _recommend = SearchSection<SearchRcmdData>();
  Rx<LoadingState<SearchRcmdData>> get recommendData => _recommend.state;

  Future<void> Function() get queryTrendingList => _baseCtr.queryTrendingList;

  @override
  void onInit() {
    super.onInit();
    final params = Get.parameters;
    hintText = params['hintText'];
    final text = params['text'];
    if (text != null) {
      controller.text = text;
      validateUid();
    }

    syncPreferences();
  }

  void syncPreferences() {
    if (!Pref.enableSearchWord) hintText = null;
    if (searchSuggestion != Pref.searchSuggestion) {
      searchSuggestion = Pref.searchSuggestion;
      _query++;
      if (searchSuggestion) {
        subInit();
        if (controller.text.isNotEmpty) onValueChanged(controller.text);
      } else {
        subDispose();
        searchSuggestList.clear();
      }
    }
    enableTrending = Pref.enableTrending;
    if (enableTrending) _baseCtr.ensureTrending();
    if (enableSearchRcmd != Pref.enableSearchRcmd) {
      enableSearchRcmd = Pref.enableSearchRcmd;
      if (enableSearchRcmd) {
        queryRecommendList();
      } else {
        _recommend.invalidate();
        recommendData.value = LoadingState<SearchRcmdData>.loading();
      }
    }
  }

  void validateUid() {
    showUidBtn.value = IdUtils.digitOnlyRegExp.hasMatch(controller.text);
  }

  void onChange(String value) {
    _submission++;
    validateUid();
    _query++;
    if (searchSuggestion) {
      if (searchSuggestList.isNotEmpty) searchSuggestList.clear();
      if (value.isNotEmpty) ctr!.add(value);
    }
  }

  void onClear() {
    _submission++;
    if (controller.value.text != '') {
      _query++;
      controller.clear();
      if (searchSuggestion) searchSuggestList.clear();
      searchFocusNode.requestFocus();
      showUidBtn.value = false;
    } else {
      Get.back();
    }
  }

  // 搜索
  Future<void> submit() async {
    if (isClosed) return;
    if (controller.text.isEmpty) {
      if (hintText.isNullOrEmpty) return;
      controller.text = hintText!;
      validateUid();
    }

    final text = controller.text;
    final page = Get.routing.route;

    final submission = ++_submission;
    bool current() => !isClosed && submission == _submission &&
        page?.isCurrent != false && controller.text == text;
    if (await PiliScheme.routePushFromUrl(text, selfHandle: true, current: current)) {
      return;
    }
    if (!current()) return;

    if (Pref.recordSearchHistory) {
      final index = historyList.indexOf(text);
      if (index != 0) {
        if (index != -1) historyList.removeAt(index);
        historyList.insert(0, text);
        GStorage.historyWord.put('cacheList', historyList.toList());
      }
    }

    searchFocusNode.unfocus();
    Get.toNamed(
      '/searchResult',
      parameters: {'tag': tag, 'keyword': text},
      arguments: {'initIndex': initIndex, 'fromSearch': true},
    )?.then((val) {
      if (isClosed || page?.isCurrent == false) return;
      searchFocusNode.requestFocus();
      if (val is bool && val) {
        onValueChanged(text);
      }
    });
  }

  Future<void> queryRecommendList() => _recommend.refresh(SearchHttp.searchRecommend);

  void onClickKeyword(String keyword, {bool clearSuggest = true}) {
    _query++;
    controller.text = keyword;
    validateUid();

    if (searchSuggestion && clearSuggest) searchSuggestList.clear();
    submit();
  }

  @override
  Future<void> onValueChanged(String value) async {
    if (isClosed || !searchSuggestion || value.isEmpty || controller.text != value) return;
    final token = ++_query;
    SearchSuggestModel? result;
    try {
      result = (await SearchHttp.searchSuggest(term: value)).dataOrNull;
    } catch (_) {
      // Suggestions are optional. An unavailable service must not block search.
    }
    if (isClosed || token != _query || controller.text != value || !searchSuggestion) return;
    searchSuggestList.value = usableSuggestions(result);
  }

  void onLongSelect(String word) {
    historyList.remove(word);
    GStorage.historyWord.put('cacheList', historyList.toList());
  }

  void onClearHistory() {
    showConfirmDialog(
      context: Get.context!,
      title: const Text('确定清空搜索历史？'),
      onConfirm: () {
        historyList.clear();
        GStorage.historyWord.delete('cacheList');
      },
    );
  }

  @override
  void onClose() {
    _recommend.invalidate();
    subDispose();
    searchFocusNode.dispose();
    controller.dispose();
    super.onClose();
  }
}
