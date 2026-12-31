import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/request_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class HistoryBaseController extends GetxController {
  RxBool pauseStatus = false.obs;

  RxBool enableMultiSelect = false.obs;
  RxInt checkedCount = 0.obs;

  final account = Accounts.history;
  bool _saving = false;

  @override
  void onInit() {
    super.onInit();
    // One query shared by all tabs.
    RequestUtils.syncHistoryStatus(onStatus: (value) {
      if (!isClosed) pauseStatus.value = value;
    });
  }

  void onClearHistory(BuildContext context, VoidCallback onSuccess) {
    showConfirmDialog(
      context: context,
      title: const Text('清空观看记录'),
      content: const Text('确定清空当前账号的全部观看记录吗？'),
      onConfirm: () async {
        if (isClosed || _saving || !identical(account, Accounts.history)) return;
        _saving = true;
        SmartDialog.showLoading(msg: '请求中');
        try {
          final res = await UserHttp.clearHistory(account: account);
          if (isClosed || !identical(account, Accounts.history)) return;
          if (res.isSuccess) {
            SmartDialog.showToast('已清空观看记录');
            onSuccess();
          } else {
            res.toast();
          }
        } finally {
          _saving = false;
          SmartDialog.dismiss();
        }
      },
    );
  }

  void onPauseHistory(BuildContext context) {
    final paused = !pauseStatus.value;
    showConfirmDialog(
      context: context,
      title: const Text('观看记录'),
      content: Text(paused ? '确定暂停记录观看历史吗？' : '确定恢复记录观看历史吗？'),
      onConfirm: () async {
        if (isClosed || _saving || !identical(account, Accounts.history)) return;
        _saving = true;
        SmartDialog.showLoading(msg: '请求中');
        try {
          final res = await UserHttp.pauseHistory(paused, account: account);
          if (!identical(account, Accounts.history)) return;
          if (res.isSuccess) {
            RequestUtils.historyPauseConfirmed(paused);
            if (isClosed) return;
            pauseStatus.value = paused;
            SmartDialog.showToast(paused ? '已暂停观看记录' : '已恢复观看记录');
          } else if (!isClosed) {
            res.toast();
          }
        } finally {
          _saving = false;
          SmartDialog.dismiss();
        }
      },
    );
  }
}
