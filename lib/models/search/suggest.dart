class SearchSuggestModel {
  SearchSuggestModel({
    this.tag,
  });

  List<SearchSuggestItem>? tag;

  SearchSuggestModel.fromJson(Map<String, dynamic> json) {
    final raw = json['tag'];
    if (raw is! List) return;
    tag = raw
        .whereType<Map<String, dynamic>>()
        .map<SearchSuggestItem>((e) => SearchSuggestItem.fromJson(e))
        .toList();
  }
}

class SearchSuggestItem {
  String? term;
  late String textRich;

  SearchSuggestItem.fromJson(Map<String, dynamic> json) {
    final value = json['term'];
    if (value is String) term = value;
    final name = json['name'];
    textRich = name is String ? name : term ?? '';
  }
}
