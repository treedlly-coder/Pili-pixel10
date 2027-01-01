import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/login_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:hive_ce/hive.dart';

abstract final class Accounts {
  static const feedKey = 'pixelHomeAv1';
  static final feedChanges = ValueNotifier<int>(0);
  static int get feedGeneration => feedChanges.value;

  static Future<void> forgetFeed() async {
    feedChanges.value++;
    await GStorage.localCache.delete(feedKey);
  }

  static late final Box<LoginAccount> account;
  static final List<Account> accountMode = List.filled(
    AccountType.values.length,
    AnonymousAccount(),
  );
  static bool get isMainVip => Pref.userInfoCache?.vipStatus == 1;
  static bool get isVideoVip => main == video ? isMainVip : true;
  static Account get main => accountMode[AccountType.main.index];
  static Account get video => accountMode[AccountType.video.index];
  static Account get heartbeat => accountMode[AccountType.heartbeat.index];
  static Account get history {
    final heartbeat = Accounts.heartbeat;
    if (heartbeat is AnonymousAccount) {
      return Accounts.main;
    }
    return heartbeat;
  }
  // static set main(Account account) => set(AccountType.main, account);

  static Future<void> init() async {
    account = await Hive.openBox(
      'account',
      compactionStrategy: (int entries, int deletedEntries) {
        return deletedEntries > 2;
      },
    );
  }

  static Future<void> refresh() {
    for (final a in account.values) {
      for (final t in a.type) {
        accountMode[t.index] = a;
      }
    }
    return Future.wait(
      (accountMode.toSet()..removeWhere((i) => i.activated)).map(
        Request.buvidActive,
      ),
    );
  }

  static Future<void> clear() async {
    await account.clear();
    for (int i = 0; i < AccountType.values.length; i++) {
      accountMode[i] = AnonymousAccount();
    }
    await forgetFeed();
    await AnonymousAccount().delete();
    Request.buvidActive(AnonymousAccount());
  }

  static Future<void> deleteAll(Set<Account> accounts) async {
    final isLoginMain = Accounts.main.isLogin;
    final removesFeed = accounts.contains(get(.recommend));
    for (int i = 0; i < AccountType.values.length; i++) {
      if (accounts.contains(accountMode[i])) {
        accountMode[i] = AnonymousAccount();
      }
    }
    if (removesFeed) await forgetFeed();
    await Future.wait(accounts.map((i) => i.delete()));
    if (isLoginMain && !Accounts.main.isLogin) {
      await LoginUtils.onLogoutMain();
    }
  }

  static Future<void> set(AccountType key, Account account) async {
    final oldAccount = accountMode[key.index]..type.remove(key);
    accountMode[key.index] = account..type.add(key);
    if (key == AccountType.recommend && !identical(oldAccount, account)) {
      await forgetFeed();
    }
    await Future.wait([?account.onChange(), ?oldAccount.onChange()]);
    if (!account.activated) await Request.buvidActive(account);
    switch (key) {
      case AccountType.main:
        await (account.isLogin
            ? LoginUtils.onLoginMain()
            : LoginUtils.onLogoutMain());
        break;
      default:
        break;
    }
  }

  @pragma("vm:prefer-inline")
  static Account get(AccountType key) {
    return accountMode[key.index];
  }

  static Map<String, LoginAccount> decodeAccounts(Map<String, dynamic> json) {
    final res = json.map(
      (key, value) => MapEntry(key, LoginAccount.fromJson(value)),
    );
    // Decode lazy cookie fields before replacing any local record.
    for (final entry in res.entries) {
      if (entry.value.mid.toString() != entry.key || entry.value.csrf.isEmpty) {
        throw const FormatException('备份账号信息无效');
      }
    }
    return res;
  }

  static Future<void> importJsonAccount(Map<String, dynamic> json) =>
      importAccounts(decodeAccounts(json));

  static Future<void> importAccounts(Map<String, LoginAccount> res) async {
    final obsolete = account.keys.where((k) => !res.containsKey(k)).toList();
    await account.putAll(res);
    await account.deleteAll(obsolete);
    accountMode.fillRange(0, accountMode.length, AnonymousAccount());
    final refreshAccounts = Accounts.refresh();
    await Future.wait([forgetFeed(), refreshAccounts]);
    if (Accounts.main.isLogin) {
      await LoginUtils.onLoginMain();
    } else {
      await LoginUtils.onLogoutMain();
    }
  }
}
