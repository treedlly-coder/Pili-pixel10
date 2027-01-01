import 'dart:async' show unawaited;
import 'dart:io' show Platform;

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
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

abstract final class LoginUtils {
  static int _revision = 0;
  static Future<bool>? _verification;
  static Future<bool> _webWrites = Future.value(true);

  static bool _current(Account account, int revision) =>
      revision == _revision && identical(account, Accounts.main);

  static final _webSession = ValueNotifier<int>(0);
  static ValueListenable<int> get webSession => _webSession;
  static int? _cleanRevision;
  static final _hosts = <String>{
    'bilibili.com', 'www.bilibili.com', 'm.bilibili.com', 'api.bilibili.com',
    'passport.bilibili.com', 'account.bilibili.com', 'space.bilibili.com',
    'live.bilibili.com', 'api.live.bilibili.com', 't.bilibili.com',
    'member.bilibili.com', 'message.bilibili.com',
  };
  static const _required = {'SESSDATA', 'DedeUserID', 'bili_jct'};
  static const _sessionNames = {
    ..._required, 'DedeUserID__ckMd5', 'sid', 'bili_sess',
    'bili_login_status', 'bili_user', 'bili_uid', 'bili_sso',
  };

  static String? _siteHost(String? address) {
    if (address == null) return null;
    final uri = Uri.tryParse(address);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.userInfo.isNotEmpty) return null;
    final host = uri.host;
    return host == 'bilibili.com' || host.endsWith('.bilibili.com') ? host : null;
  }

  static void observeWebOrigin(String? address) {
    final host = _siteHost(address);
    if (host != null) _hosts.add(host);
  }

  static bool isWebStorageTarget(String? origin) {
    final host = _siteHost(origin);
    if (host == null) return false;
    // The login page and verification challenges use their own storage.
    return !host.split('.').any(const {
      'passport', 'security', 'captcha', 'verify', 'sso', 'risk', 'account',
    }.contains);
  }

  static Future<void> _clearSiteStorage() async {
    if (!Platform.isAndroid) return;
    // This Android API only lists origin-scoped AppCache/Web SQL storage.
    // A global purge would also destroy data belonging to unrelated sites.
    final targets = <String>{};
    try {
      final origins = await web.WebStorageManager.instance().getOrigins();
      for (final entry in origins) {
        final origin = entry.origin;
        observeWebOrigin(origin);
        if (origin != null && isWebStorageTarget(origin)) targets.add(origin);
      }
    } catch (_) {
      // Unsupported enumeration never warrants clearing unrelated websites.
      return;
    }
    for (final origin in targets) {
      await web.WebStorageManager.instance().deleteOrigin(origin: origin);
    }
  }

  static Future<Map<String, List<web.Cookie>>> _sessions(
    web.CookieManager manager,
  ) async {
    final rows = await Future.wait([
      for (final host in _hosts.toList())
        manager.getCookies(url: web.WebUri('https://$host/')).then(
          (cookies) => MapEntry(host, cookies.where(
            (c) => _sessionNames.contains(c.name) && c.value?.toString().isNotEmpty == true,
          ).toList()),
        ),
    ]);
    return Map.fromEntries(rows);
  }

  static Future<bool> _clearSessions(
    web.CookieManager manager,
    Map<String, List<web.Cookie>> existing,
  ) async {
    final root = web.WebUri('https://www.bilibili.com/');
    final names = existing.values.expand((row) => row.map((c) => c.name)).toSet();
    if (names.isEmpty) return true;
    await Future.wait([
      for (final name in names)
        manager.deleteCookie(url: root, name: name, domain: '.bilibili.com'),
    ]);
    // Android's cookie read API can omit domain/path attributes. After
    // removing parent-domain cookies, clear host-only and subdomain copies.
    final remaining = await _sessions(manager);
    for (final entry in remaining.entries) {
      if (entry.value.isEmpty) continue;
      final host = entry.key;
      final url = web.WebUri('https://$host/');
      await Future.wait([
        for (final cookie in entry.value)
          for (final domain in <String?>[null, '.$host'])
            manager.deleteCookie(
              url: url, name: cookie.name, domain: domain, path: cookie.path ?? '/',
            ),
      ]);
    }
    return (await _sessions(manager)).values.every((row) => row.isEmpty);
  }

  // Serialize mutations of the single platform cookie store. An in-flight
  // stale write must settle before the next account is allowed to load.
  static Future<bool> _writeWebCookies(
    Account account,
    int revision, {
    bool clear = false,
  }) {
    return _webWrites = _webWrites.then((_) async {
      if (!_current(account, revision)) return false;
      try {
        final manager = web.CookieManager.instance();
        final cookies = account.cookieJar.toList();
        final expected = <String, String>{
          if (!clear && account.isLogin)
            for (final cookie in cookies)
              if (_required.contains(cookie.name)) cookie.name: cookie.value,
        };
        final reset = clear || (_cleanRevision != revision && revision > 0);
        final stale = !reset && (await _sessions(manager)).values
            .expand((row) => row).any((cookie) => expected.isEmpty ||
                (_required.contains(cookie.name) &&
                    expected[cookie.name] != cookie.value?.toString()));
        if (!_current(account, revision)) return false;
        if (reset || stale) {
          _cleanRevision = null;
          await _clearSiteStorage();
          if (!_current(account, revision) ||
              !await _clearSessions(manager, await _sessions(manager))) return false;
        }
        if (!_current(account, revision)) return false;
        _cleanRevision = revision;
        if (clear || !account.isLogin) return true;
        if (!_required.every((name) => expected[name]?.isNotEmpty == true) ||
            expected['DedeUserID'] != account.mid.toString()) return false;

        final url = web.WebUri('https://www.bilibili.com/');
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
            ).then((ok) => ok || !_required.contains(cookie.name),
                onError: (Object _) => !_required.contains(cookie.name)),
        ]);
        if (!_current(account, revision) || results.contains(false)) return false;
        final visible = await _sessions(manager);
        final root = visible['www.bilibili.com']!;
        return _current(account, revision) &&
            _required.every((name) => root.any((c) => c.name == name)) &&
            visible.values.expand((row) => row).every((c) =>
                !_required.contains(c.name) || c.value?.toString() == expected[c.name]);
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
    _webSession.value = revision;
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
