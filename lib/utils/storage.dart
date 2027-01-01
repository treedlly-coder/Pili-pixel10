import 'dart:convert';

import 'package:PiliPlus/plugin/pl_player/models/fullscreen_layout.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';

import 'dart:typed_data';

import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/utils/legacy_filter_adapter.dart';
import 'package:PiliPlus/utils/launch_settings.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account_adapter.dart';
import 'package:PiliPlus/utils/accounts/account_type_adapter.dart';
import 'package:PiliPlus/utils/accounts/cookie_jar_adapter.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/set_int_adapter.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:hive_ce/hive.dart';
import 'package:path/path.dart' as path;

abstract final class GStorage {
  static late final Box<UserInfoData> userInfo;
  static late final Box<dynamic> historyWord;
  static late final Box<dynamic> localCache;
  static late final Box<dynamic> setting;
  static late final Box<dynamic> video;
  // Kept only for reading older backups and removing obsolete preferences.
  static const _retired = {
    'enableHA', 'hardwareDecoding', 'audioOutput', 'videoSync', 'autosync',
    'audioNormalization', 'fallbackNormalization',
    'setSystemBrightness',
    'webdavUri', 'webdavUsername', 'webdavPassword', 'webdavDirectory',
    'enableAi', 'enableAiChat', 'aiApiUrl', 'aiApiKey', 'aiModel',
    'aiModelListCache', 'aiModelListCacheTime', 'aiPromptTemplates',
    'aiAutoScroll', 'aiReasoningEffort',
    'appFont',
    'appFontWeight',
    'appFontWeightV2',
    'customAppFont',
    'customAppFontNames',
    'customFontPath',
    'customFontFamily',
    'customFontName',
    'textScale',
    'minimizeOnExit',
    'windowSize',
    'windowPosition',
    'isWindowMaximized',
    'showWindowTitleBar',
    'badCertificateCallback',
    'showTrayIcon',
    'showRefreshFAB',
    'pauseOnMinimize',
    'enableTapDm',
    'enableTwoFingerDoubleTapDm',
    'biliSendCommAntifraud',
    'audioPlayMode',
    'autoWearMedal',
    'autoAudioOnlyInBackground',
    'continuePlayInBackground',
    'customDanmakuFontFamily',
    'customDanmakuFontName',
    'customDanmakuFontPath',
    'danmakuBlockType',
    'danmakuDuration',
    'danmakuEnlarge',
    'danmakuEnlargeLogBase',
    'danmakuEnlargeThreshold',
    'danmakuFilterEnabled',
    'danmakuFixedV',
    'danmakuFontScale',
    'danmakuFontScaleFS',
    'danmakuFontSyncMode',
    'danmakuLineHeight',
    'danmakuMassiveMode',
    'danmakuOpacity',
    'danmakuShowArea',
    'danmakuStatic2Scroll',
    'danmakuStaticDuration',
    'danmakuWeight',
    'defaultToastOp',
    'dmChartSource',
    'downloadPath',
    'enableBackgroundPlay',
    'enableCustomDanmakuFont',
    'enableDanmakuMask',
    'enableDmCount',
    'enableFullScreenSC',
    'enableGradientBg',
    'enableMYBar',
    'enableShowDanmaku',
    'enableShowLiveDanmaku',
    'floatingNavBar',
    'fontWeight',
    'fullScreenSCOpacity',
    'fullScreenSCScale',
    'fullScreenSCWidth',
    'mergeDanmaku',
    'mergeDanmakuCrossMode',
    'mergeDanmakuMarkPosition',
    'mergeDanmakuMarkThreshold',
    'mergeDanmakuMaxCosine',
    'mergeDanmakuMaxDistance',
    'mergeDanmakuRepresentativePercent',
    'mergeDanmakuSkipAdvanced',
    'mergeDanmakuSkipBottom',
    'mergeDanmakuSkipSubtitle',
    'mergeDanmakuUsePinyin',
    'mergeDanmakuWindowSeconds',
    'autoPiP',
    'enableInAppPip',
    'enableInAppPipToSystemPip',
    'pipNoDanmaku',
    'showCacheBtn',
    'showDmChart',
    'showVipDanmaku',
    'strokeWidth',
    'superChatTimeType',
    'superChatType',
    'superResolutionType',
  };
  static Map<dynamic, dynamic> _cleanSettings(Map<dynamic, dynamic> data) {
    final result = Map<dynamic, dynamic>.of(data);
    result.removeWhere((k, _) => _retired.contains(k));
    for (final k in [
      SettingBoxKey.preferCodecs,
      SettingBoxKey.preferCodecsCellular,
    ]) {
      final list = result[k];
      if (list is List)
        result[k] = list.where(const {'AVC', 'HEVC', 'AV1'}.contains).toList();
    }
    final layout = result[SettingBoxKey.fullscreenLayout];
    if (layout != null) {
      result[SettingBoxKey.fullscreenLayout] = FullscreenLayout.fromJson(
        layout,
        fallback: FullscreenLayout.defaults(isMobile: true),
      ).toJson();
    }
    for (final key in [
      SettingBoxKey.defaultVideoQa,
      SettingBoxKey.defaultVideoQaCellular,
      SettingBoxKey.defaultVideoQaHalfScreen,
    ]) {
      final value = result[key];
      if (value != null && !VideoQuality.values.any((q) => q.code == value))
        result.remove(key);
    }
    for (final key in [
      SettingBoxKey.liveQuality,
      SettingBoxKey.liveQualityCellular,
    ]) {
      if (!LiveQuality.values.any((q) => q.code == result[key]))
        result.remove(key);
    }
    for (final key in [
      SettingBoxKey.defaultAudioQa,
      SettingBoxKey.defaultAudioQaCellular,
    ]) {
      if (!AudioQuality.values.any((q) => q.code == result[key]))
        result.remove(key);
    }
    return result;
  }

  static const exportableLocalCacheKeys = [
    'historyPause',
    'blackMids',
    'dynamicsBlockedMids',
    'whitelistMids',
    'recommendBlockedMids',
    'replyBlockedMids',
    'remarkMids',
  ];

  /// 本机凭据、对应服务地址、权限选项及临时缓存不随设置迁移。
  static const nonExportableSettingKeys = {
    SettingBoxKey.enableSystemProxy,
    SettingBoxKey.systemProxyHost,
    SettingBoxKey.systemProxyPort,
    SettingBoxKey.enableDocProvider,
    SettingBoxKey.buvid,
  };
  static late final Box<Uint8List>? reply;

  static Future<void> init() async {
    Hive.init(path.join(appSupportDirPath, 'hive'));
    regAdapter();

    await Future.wait([
      // 登录用户信息
      Hive.openBox<UserInfoData>(
        'userInfo',
        compactionStrategy: (int entries, int deletedEntries) {
          return deletedEntries > 2;
        },
      ).then((res) => userInfo = res),
      // 本地缓存
      Hive.openBox(
        'localCache',
        compactionStrategy: (int entries, int deletedEntries) {
          return deletedEntries > 4;
        },
      ).then((res) => localCache = res),
      // 设置
      Hive.openBox('setting').then((res) => setting = res),
      // 搜索历史
      Hive.openBox(
        'historyWord',
        compactionStrategy: (int entries, int deletedEntries) {
          return deletedEntries > 10;
        },
      ).then((res) => historyWord = res),
      // 视频设置
      Hive.openBox('video').then((res) => video = res),
      Accounts.init(),
    ]);
    final old = setting.keys.where(_retired.contains).toList();
    if (old.isNotEmpty) await setting.deleteAll(old);
    final repairs = launchSettingRepairs(setting.containsKey, setting.get);
    if (repairs.isNotEmpty) await setting.putAll(repairs);
    final layout = setting.get(SettingBoxKey.fullscreenLayout);
    if (layout is Map && layout['version'] == 1) {
      final regions = layout['regions'];
      final header = regions is Map ? regions['header'] : null;
      final hidden = layout['hidden'];
      if ((header is List && header.contains('pip')) ||
          (hidden is List && hidden.contains('pip'))) {
        await setting.put(SettingBoxKey.fullscreenLayout, FullscreenLayout.fromJson(
          layout, fallback: FullscreenLayout.defaults(isMobile: true),
        ).toJson());
      }
    }
    if (localCache.containsKey('danmakuFilterRules'))
      await localCache.delete('danmakuFilterRules');

    if (Pref.saveReply) {
      reply = await Hive.openBox<Uint8List>(
        'reply',
        keyComparator: _intStrDescKeyComparator,
        compactionStrategy: (entries, deletedEntries) {
          return deletedEntries > 10;
        },
      );
    } else {
      reply = null;
    }
  }

  static String exportAllSettings() {
    // 导出需要保存的 localCache 数据，排除临时数据
    final localCacheData = <String, dynamic>{};
    for (final key in exportableLocalCacheKeys) {
      final value = localCache.get(key);
      if (value != null) {
        localCacheData[key] = _encodeLocalCacheValue(key, value);
      }
    }

    // 导出设置项时排除本机临时缓存
    final settingData = Map<String, dynamic>.from(
      _cleanSettings(setting.toMap()),
    )..removeWhere((key, _) => nonExportableSettingKeys.contains(key));

    return Utils.jsonEncoder.convert({
      setting.name: settingData,
      video.name: video.toMap(),
      localCache.name: localCacheData,
    });
  }

  static Future<void> importAllSettings(String data) =>
      importAllJsonSettings(jsonDecode(data));

  static Future<List<void>> importAllJsonSettings(
    Map<String, dynamic> map,
  ) {
    final incoming = _cleanSettings(map[setting.name]);
    final incomingVideo = Map<dynamic, dynamic>.of(map[video.name] as Map);
    incoming.addAll(launchSettingRepairs(incoming.containsKey, (k) => incoming[k]));
    // Decode all local data before starting any Hive writes. A bad cache
    // section must not leave settings replaced after a failed import.
    final decoded = decodeLocalSettings(
      map.containsKey(localCache.name) ? map[localCache.name] : const <String, dynamic>{},
    );
    // Preserve device secrets and their associated endpoints as a unit.
    for (final key in nonExportableSettingKeys) {
      incoming.remove(key);
      if (setting.containsKey(key)) incoming[key] = setting.get(key);
    }
    final futures = <Future<void>>[
      setting.putAll(incoming).then((_) => setting.deleteAll(
        setting.keys.where((key) => !incoming.containsKey(key)).toList(),
      )),
      video.putAll(incomingVideo).then((_) => video.deleteAll(
        video.keys.where((key) => !incomingVideo.containsKey(key)).toList(),
      )),
    ];

    if (decoded.isNotEmpty) futures.add(localCache.putAll(decoded));
    return Future.wait(futures);
  }

  static Map<String, dynamic> decodeLocalSettings(Object? raw) {
    if (raw is! Map) throw const FormatException('本地配置格式不正确');
    final decoded = <String, dynamic>{};
    for (final key in exportableLocalCacheKeys) {
      if (!raw.containsKey(key)) continue;
      final value = raw[key];
      if (key == 'historyPause' && value is! bool) {
        throw const FormatException('历史开关格式不正确');
      }
      if ((key == 'blackMids' || key == 'dynamicsBlockedMids') &&
          (value is! List || value.any((item) => item is! int))) {
        throw const FormatException('屏蔽名单格式不正确');
      }
      decoded[key] = _decodeLocalCacheValue(key, value);
    }
    return decoded;
  }

  static void regAdapter() {
    Hive
      ..registerAdapter(OwnerAdapter())
      ..registerAdapter(UserInfoDataAdapter())
      ..registerAdapter(LevelInfoAdapter())
      ..registerAdapter(BiliCookieJarAdapter())
      ..registerAdapter(LoginAccountAdapter())
      ..registerAdapter(AccountTypeAdapter())
      ..registerAdapter(SetIntAdapter())
      ..registerAdapter(LegacyFilterAdapter());
  }

  static dynamic _encodeLocalCacheValue(String key, dynamic value) {
    return switch (key) {
      'blackMids' ||
      'dynamicsBlockedMids' => value is Set ? value.toList() : value,
      'whitelistMids' ||
      'recommendBlockedMids' ||
      'replyBlockedMids' ||
      'remarkMids' =>
        value is Map ? value.map((k, v) => MapEntry(k.toString(), v)) : value,
      _ => value,
    };
  }

  static dynamic _decodeLocalCacheValue(String key, dynamic value) {
    return switch (key) {
      'blackMids' || 'dynamicsBlockedMids' =>
        value is List ? value.whereType<int>().toSet() : value,
      'whitelistMids' ||
      'recommendBlockedMids' ||
      'replyBlockedMids' ||
      'remarkMids' =>
        value is Map
            ? value.map(
                (k, v) =>
                    MapEntry(k.toString(), v is String ? v : v.toString()),
              )
            : value,
      _ => value,
    };
  }

  static Future<List<void>> compact() {
    return Future.wait([
      userInfo.compact(),
      historyWord.compact(),
      localCache.compact(),
      setting.compact(),
      video.compact(),
      Accounts.account.compact(),
      ?reply?.compact(),
    ]);
  }

  static Future<List<void>> close() {
    return Future.wait([
      userInfo.close(),
      historyWord.close(),
      localCache.close(),
      setting.close(),
      video.close(),
      Accounts.account.close(),
      ?reply?.close(),
    ]);
  }

  static Future<List<void>> clear() {
    return Future.wait([
      userInfo.clear(),
      historyWord.clear(),
      localCache.clear(),
      setting.clear(),
      video.clear(),
      Accounts.clear(),
      ?reply?.clear(),
    ]);
  }

  static int _intStrDescKeyComparator(dynamic k1, dynamic k2) {
    if (k1 is int) {
      if (k2 is int) {
        return k2.compareTo(k1);
      } else {
        return -1;
      }
    } else if (k2 is String) {
      final lenCompare = k2.length.compareTo((k1 as String).length);
      if (lenCompare == 0) {
        return k2.compareTo(k1);
      } else {
        return lenCompare;
      }
    } else {
      return 1;
    }
  }
}
