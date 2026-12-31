import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/models_new/history/data.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/pages/common/multi_select/base.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/confirmed_removal.dart';
import 'package:flutter/widgets.dart' show Text;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

String? historyKey(HistoryItemModel item) {
  final business = item.history.business;
  if (business == null || business.isEmpty || item.kid == null) return null;
  return '${business}_${item.kid}';
}

mixin HistoryRemoval
    on
        CommonListController<HistoryData, HistoryItemModel>,
        CommonMultiSelectMixin<HistoryItemModel>,
        DeleteItemMixin<HistoryData, HistoryItemModel> {
  Account get account;

  Future<void> removeHistory(Iterable<HistoryItemModel> items) async {
    if (isClosed || !identical(account, Accounts.history)) return;
    final keys = items.map(historyKey).nonNulls.toSet();
    if (keys.isEmpty) return;
    SmartDialog.showLoading(msg: '请求中');
    try {
      final res = await UserHttp.delHistory(keys.join(','), account: account);
      if (isClosed || !identical(account, Accounts.history)) return;
      if (res.isSuccess) {
        this.removeConfirmed(keys, historyKey);
        SmartDialog.showToast('已删除');
      } else {
        res.toast();
      }
    } finally {
      SmartDialog.dismiss();
    }
  }

  @override
  void onRemove() {
    final selected = this.selectedRows;
    if (selected.isEmpty) return;
    showConfirmDialog(
      context: Get.context!,
      title: const Text('提示'),
      content: const Text('确认删除所选历史记录吗？'),
      onConfirm: () => removeHistory(selected),
    );
  }
}
