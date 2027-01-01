import 'dart:async' show unawaited;

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/request_utils.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart' show Digest;
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

abstract final class LoginUtils {
  static int _revision = 0;
  static Future<bool>? _verification;
  static Future<bool> _webWrites = Future.value(true);

  static bool _current(Account account, int revision) =>
      revision == _revision && identical(account, Accounts.main);

  // Serialize WebView changes. An older write already on the platform must
  // finish before the new identity is installed, including A -> B -> A.
  static Future<bool> _writeWebCookies(
    Account account,
    int revision, {
    bool clear = false,
  }) {
    return _webWrites = _webWrites.then((_) async {
      if (!_current(account, revision)) return false;
      try {
        final manager = web.CookieManager.instance();
        final url = web.WebUri('https://www.bilibili.com/');
        final cookies = account.cookieJar.toList();
        const auth = {'SESSDATA', 'DedeUserID', 'DedeUserID__ckMd5', 'bili_jct', 'sid'};
        // Only remove the Bilibili session mirrored in this WebView. Leave
        // saved accounts, the native cookie jars and unrelated domains alone.
        await Future.wait([
          for (final name in auth)
            if (clear || !account.isLogin || !cookies.any((c) => c.name == name))
              manager.deleteCookie(url: url, name: name, domain: '.bilibili.com'),
        ]);
        if (!_current(account, revision)) return false;
        if (clear || !account.isLogin) return true;
        final results = await Future.wait([
          for (final cookie in cookies)
            manager.setCookie(
              url: url,
              name: cookie.name,
              value: cookie.value,
              path: cookie.path ?? '/',
              domain: '.bilibili.com',
              isSecure: cookie.secure,
              isHttpOnly: cookie.httpOnly,
            ),
        ]);
        return _current(account, revision) && results.every((ok) => ok);
      } catch (_) {
        return false;
      }
    });
  }

  static Future<bool> setWebCookie() async {
    final account = Accounts.main;
    final revision = _revision;
    final pending = _verification;
    if (pending != null && !await pending) return false;
    if (!_current(account, revision)) return false;
    if (account.isLogin && !Get.find<AccountService>().isLogin.value) return false;
    return _writeWebCookies(account, revision);
  }

  static Future<void> _resetProfile(Account account, int revision) {
    GlobalData().coins = null;
    Get.find<AccountService>()
      ..face.value = ''
      ..isLogin.value = false;
    unawaited(_writeWebCookies(account, revision, clear: true));
    return GStorage.userInfo.delete('userInfoCache');
  }

  static Future<bool> onLoginMain({bool notify = true, Future<void>? ready}) {
    final account = Accounts.main;
    final revision = ++_revision;
    return _verification = _verifyMain(account, revision, notify, ready);
  }

  static Future<bool> _verifyMain(
    Account account,
    int revision,
    bool notify,
    Future<void>? ready,
  ) async {
    bool current() => _current(account, revision);
    // Invalidate visible lists before activation or network verification.
    await Future.wait<void>([_resetProfile(account, revision), ?ready]);
    if (!current() || !account.isLogin) return false;
    try {
      final res = await UserHttp.userInfo();
      if (!current()) return false;
      if (res case Success(:final response)) {
        if (response.isLogin == true && response.mid == account.mid) {
          await GStorage.userInfo.put('userInfoCache', response);
          if (!current()) return false;
          GlobalData().coins = response.money;
          final service = Get.find<AccountService>();
          service.face.value = response.face ?? '';
          service.isLogin.value = true;
          unawaited(_writeWebCookies(account, revision));
          unawaited(RequestUtils.syncHistoryStatus());
          if (notify) SmartDialog.showToast('主账号登录成功');
          return true;
        }
      }
    } catch (_) {
      // A network failure is not proof that the saved credentials expired.
    }
    if (current()) SmartDialog.showToast('主账号验证失败，已保留账号，请稍后重试');
    return false;
  }

  static Future<void> onLogoutMain() {
    _verification = null;
    return _resetProfile(Accounts.main, ++_revision);
  }

  static String generateBuvid() {
    final md5Str = Digest(
      List.generate(16, (_) => Utils.random.nextInt(256)),
    ).toString().toUpperCase();
    return 'XY${md5Str[2]}${md5Str[12]}${md5Str[22]}$md5Str';
  }

  // static String getUUID() {
  //   return const Uuid().v4().replaceAll('-', '');
  // }

  // static String generateBuvid() {
  //   String uuid = getUUID() + getUUID();
  //   return 'XY${uuid.substring(0, 35).toUpperCase()}';
  // }

  static String genDeviceId() {
    // https://github.com/bilive/bilive_client/blob/2873de0532c54832f5464a4c57325ad9af8b8698/bilive/lib/app_client.ts#L62
    final time = DateTime.now();

    final List<int> bytes = [
      ...Iterable.generate(16, (_) => Utils.random.nextInt(256)),
      _dec2bcd(time.year ~/ 100),
      _dec2bcd(time.year % 100),
      _dec2bcd(time.month),
      _dec2bcd(time.day),
      _dec2bcd(time.hour),
      _dec2bcd(time.minute),
      _dec2bcd(time.second),
      ...Iterable.generate(8, (_) => Utils.random.nextInt(256)),
    ];
    final check = (bytes.sum & 0xFF).toRadixString(16).padLeft(2, '0');

    return Digest(bytes).toString() + check;
  }

  static int _dec2bcd(int dec) {
    assert(0 <= dec && dec < 100);
    return ((dec ~/ 10) << 4) | (dec % 10);
  }
}
