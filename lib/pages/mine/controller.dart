import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart'
    show RefreshIndicatorState;
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/models/common/later_view_type.dart';
import 'package:PiliPlus/models/common/mine_tab_type.dart';
import 'package:PiliPlus/models/common/theme/theme_type.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/models/user/stat.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/data.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/list.dart';
import 'package:PiliPlus/models_new/history/data.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/models_new/later/data.dart';
import 'package:PiliPlus/models_new/later/list.dart';
import 'package:PiliPlus/models_new/sub/sub/data.dart';
import 'package:PiliPlus/models_new/sub/sub/list.dart';
import 'package:PiliPlus/pages/common/common_controller.dart'
    show ScrollOrRefreshMixin;
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/account_request.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide RefreshIndicatorState;

class MineController extends GetxController
    with AccountMixin, ScrollOrRefreshMixin {
  @override
  AccountService accountService = Get.find<AccountService>();

  @override
  final ScrollController scrollController = ScrollController();

  @override
  final GlobalKey<RefreshIndicatorState> refreshKey =
      GlobalKey<RefreshIndicatorState>();

  @override
  Future<void> showRefresh() => refreshKey.currentState?.show() ?? onRefresh();

  @override
  void onClose() {
    _profile.cancel();
    for (final tab in tabCtr()) {
      tab.invalidatePending();
      tab.onClose();
    }
    scrollController.dispose();
    super.onClose();
  }

  // 用户信息 头像、昵称、lv
  final Rx<UserInfoData> userInfo = UserInfoData().obs;
  // 用户状态 动态、关注、粉丝
  final Rx<UserStat> userStat = const UserStat().obs;

  final Rx<ThemeType> themeType = Pref.themeType.obs;

  ThemeType get nextThemeType =>
      ThemeType.values[(themeType.value.index + 1) % ThemeType.values.length];

  late final list = <({IconData icon, String title, VoidCallback onTap})>[
    (
      icon: CustomIcons.history,
      title: '观看记录',
      onTap: () {
        if (isLogin) {
          Get.toNamed('/history');
        }
      },
    ),
    (
      icon: CustomIcons.subscriptions_outlined,
      title: '我的订阅',
      onTap: () {
        if (isLogin) {
          Get.toNamed('/subscription');
        }
      },
    ),
    (
      icon: CustomIcons.watch_later_outlined,
      title: '稍后再看',
      onTap: () {
        if (isLogin) {
          Get.toNamed('/later');
        }
      },
    ),
  ];

  late final Set<MineTabType> mineTabs;
  FavCtr? favCtr;
  HistoryCtr? historyCtr;
  LaterCtr? laterCtr;
  SubCtr? subCtr;

  Iterable<MineRefreshMixin> tabCtr() sync* {
    if (favCtr != null) yield favCtr!;
    if (historyCtr != null) yield historyCtr!;
    if (laterCtr != null) yield laterCtr!;
    if (subCtr != null) yield subCtr!;
  }

  void _initTabs() {
    mineTabs = Pref.mineTabs;
    for (final tab in mineTabs) {
      switch (tab) {
        case .favorite:
          favCtr = FavCtr();
        case .history:
          historyCtr = HistoryCtr();
        case .later:
          laterCtr = LaterCtr();
        case .sub:
          subCtr = SubCtr();
      }
    }
  }

  @override
  void onInit() {
    super.onInit();
    _initTabs();
    final userInfoCache = Pref.userInfoCache;
    if (isLogin && Accounts.main.isLogin) {
      if (userInfoCache != null && userInfoCache.mid == Accounts.main.mid) {
        userInfo.value = userInfoCache;
      }
      queryUserInfo();
      tabCtr().forEach((ctr) => ctr.queryData());
    }
  }

  bool get isLogin => accountService.isLogin.value;

  final _profile = AccountRequest();

  Future<void> queryUserInfo() async {
    final current = _profile.begin(() => Accounts.main);
    final res = await UserHttp.userInfo();
    if (isClosed || !current() || !isLogin) return;
    if (res case Success(:final response)) {
      if (response.isLogin == true) {
        if (response.mid != Accounts.main.mid) return;
        GlobalData().coins = response.money;
        userInfo.value = response;
        if (response != Pref.userInfoCache) {
          GStorage.userInfo.put('userInfoCache', response);
        }
        accountService
          ..face.value = response.face ?? ''
          ..isLogin.value = true;
      } else {
        _onLogoutMain();
        return;
      }
    } else {
      final errMsg = res.toString();
      SmartDialog.showToast(errMsg);
      if (errMsg == '账号未登录') {
        _onLogoutMain();
        return;
      }
    }
    final stats = await UserHttp.userStatOwner();
    if (isClosed || !current() || !isLogin) return;
    if (stats case Success(:final response)) {
      userStat.value = response;
    }
  }

  void _onLogoutMain() => Accounts.deleteAll({Accounts.main});

  void onChangeTheme() {
    final newVal = nextThemeType;
    themeType.value = newVal;
    GStorage.setting.put(SettingBoxKey.themeMode, newVal.index);
    Get.changeThemeMode(ThemeUtils.themeMode = newVal.toThemeMode);
  }

  void push(String name) {
    late final mid = userInfo.value.mid;
    if (isLogin && mid != null) {
      Get.toNamed('/$name?mid=$mid');
    }
  }

  void onLogin([bool longPress = false]) {
    if (!accountService.isLogin.value || longPress || userInfo.value.mid == null) {
      Get.toNamed('/loginPage');
    } else {
      Get.toNamed('/member?mid=${userInfo.value.mid}');
    }
  }

  @override
  Future<void> onRefresh({bool isManual = true}) {
    if (!accountService.isLogin.value) {
      return Future.syncValue(null);
    }
    return Future.wait([
      if (isManual) queryUserInfo(),
      for (final tab in tabCtr()) tab.onRefresh(isManual: isManual),
    ]);
  }

  @override
  void onChangeAccount(bool isLogin) {
    _profile.cancel();
    final cached = isLogin ? Pref.userInfoCache : null;
    userInfo.value = cached != null && cached.mid == Accounts.main.mid
        ? cached
        : UserInfoData();
    userStat.value = const UserStat();
    for (final tab in tabCtr()) {
      tab.discardAccount();
    }
    if (isLogin) onRefresh();
  }
}

const _ps = 20;

mixin MineRefreshMixin<R, T> on CommonListController<R, T> {
  int? count;

  void discardAccount() {
    invalidatePending();
    count = null;
    page = 1;
    isEnd = false;
    loadingState.value = LoadingState<List<T>?>.loading();
  }

  @override
  void checkIsEnd(int length) {
    if (count != null && length >= count!) {
      isEnd = true;
    }
  }

  @override
  Future<void> onRefresh({bool isManual = true}) {
    count = null;
    if (isManual) {
      return super.onRefresh().whenComplete(scrollController.jumpToTop);
    }
    return super.onRefresh();
  }
}

class FavCtr extends CommonListController<FavFolderData, FavFolderInfo>
    with MineRefreshMixin {
  @override
  List<FavFolderInfo>? getDataList(FavFolderData response) {
    count = response.count;
    if (response.hasMore == false) isEnd = true;
    return response.list;
  }

  @override
  Future<LoadingState<FavFolderData>> customGetData() => FavHttp.userfavFolder(
    pn: page,
    ps: _ps,
    mid: Accounts.main.mid,
  );
}

class HistoryCtr extends CommonListController<HistoryData, HistoryItemModel>
    with MineRefreshMixin {
  int? viewAt;
  int? max;

  @override
  List<HistoryItemModel>? getDataList(HistoryData response) {
    final last = response.list?.lastOrNull;
    if (last == null) {
      isEnd = true;
      max = viewAt = null;
    } else {
      isEnd = false;
      max = last.history.oid;
      viewAt = last.viewAt;
    }
    return response.list;
  }

  @override
  Future<LoadingState<HistoryData>> customGetData() => UserHttp.historyList(
    type: 'all',
    viewAt: viewAt,
    max: max,
    ps: _ps,
    account: Accounts.history,
  );

  @override
  Future<void> onRefresh({bool isManual = true}) {
    viewAt = null;
    max = null;
    return super.onRefresh(isManual: isManual);
  }
}

class LaterCtr extends CommonListController<LaterData, LaterItemModel>
    with MineRefreshMixin {
  @override
  List<LaterItemModel>? getDataList(LaterData response) {
    count = response.count;
    return response.list;
  }

  @override
  Future<LoadingState<LaterData>> customGetData() => UserHttp.seeYouLater(
    page: page,
    ps: _ps,
    viewed: LaterViewType.all.type,
  );
}

class SubCtr extends CommonListController<SubData, SubItemModel>
    with MineRefreshMixin {
  @override
  List<SubItemModel>? getDataList(SubData response) {
    count = response.count;
    if (response.hasMore == false) isEnd = true;
    return response.list;
  }

  @override
  Future<LoadingState<SubData>> customGetData() => UserHttp.userSubFolder(
    pn: page,
    ps: _ps,
    mid: Accounts.main.mid,
  );
}
