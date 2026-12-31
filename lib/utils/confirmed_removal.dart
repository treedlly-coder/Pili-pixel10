import 'package:PiliPlus/pages/common/multi_select/base.dart';

/// Match the server's confirmation against the current rows. While the request
/// was pending another delete, sort or search may have replaced every index.
extension ConfirmedRemoval<R, T extends MultiSelectData> on DeleteItemMixin<R, T> {
  List<T> get selectedRows =>
      loadingState.value.dataOrNull?.where((row) => row.checked).toList() ?? <T>[];

  void removeConfirmed<K extends Object>(
    Set<K> keys,
    K? Function(T item) keyOf, {
    void Function(int count)? updateCount,
  }) {
    if (isClosed || keys.isEmpty) return;
    final rows = loadingState.value.dataOrNull;
    if (rows == null || rows.isEmpty) return;
    final matched = <T>{};
    final unique = <K>{};
    for (final item in rows) {
      final key = keyOf(item);
      if (key != null && keys.contains(key)) {
        matched.add(item);
        unique.add(key);
      }
    }
    if (matched.isEmpty) return;
    if (enableMultiSelect.value) {
      for (final item in rows) {
        item.checked = false;
      }
      allSelected?.value = false;
    }
    updateCount?.call(unique.length);
    afterDelete(matched);
  }
}
