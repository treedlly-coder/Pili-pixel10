import 'dart:io' show Platform;

import 'package:collection/collection.dart';
import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/pixel10_release.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

abstract final class Update {
  // 检查更新
  static Future<void> checkUpdate([bool isAuto = true]) async {
    if (BuildConfig.pixelChannel == 'preview') {
      if (!isAuto) SmartDialog.showToast('预览版请从项目的 Actions 下载新构建');
      return;
    }
    if (kDebugMode) return;
    SmartDialog.dismiss();
    try {
      final res = await Request().get(
        Api.latestApp,
        options: Options(
          headers: {'user-agent': BrowserUa.mob},
          extra: {'account': const NoAccount()},
        ),
      );
      if (res.data is! List || (!BuildConfig.isPixel10 && res.data.isEmpty)) {
        if (!isAuto) {
          SmartDialog.showToast('检查更新失败，GitHub接口未返回数据，请检查网络');
        }
        return;
      }
      final bool includePreRelease = Pref.preReleaseUpdate;
      final releases = res.data as List;
      final Map<String, dynamic> data;
      final Map<String, dynamic>? bestAsset;
      if (BuildConfig.isPixel10) {
        final latest = latestPixelRelease(
          releases,
          includePreRelease: includePreRelease,
        );
        if (latest == null || latest.code <= BuildConfig.versionCode) {
          if (!isAuto) SmartDialog.showToast('暂无可用更新');
          return;
        }
        data = latest.release;
        bestAsset = latest.asset;
      } else {
        final release = releases.firstWhereOrNull(
          (e) => includePreRelease || e['prerelease'] != true,
        );
        if (release == null ||
            BuildConfig.buildTime >=
                DateTime.parse(release['created_at']).millisecondsSinceEpoch ~/
                    1000) {
          if (!isAuto) SmartDialog.showToast('已是最新版本');
          return;
        }
        data = release;
        bestAsset = Platform.isAndroid ? await _findBestAsset(data) : null;
      }
      if (isAuto && Pref.skipVersion == data['tag_name']) return;
      SmartDialog.show(
        animationType: SmartAnimationType.centerFade_otherSlide,
        builder: (context) {
          final colorScheme = ColorScheme.of(context);
          Widget downloadBtn(String text, {String? ext, String? url}) =>
              TextButton(
                onPressed: () => onDownload(data, ext: ext, url: url),
                child: Text(text),
              );
          return AlertDialog(
            title: const Text('🎉 发现新版本 '),
            content: SizedBox(
              height: 280,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${data['tag_name']}',
                      style: const TextStyle(fontSize: 20),
                    ),
                    const SizedBox(height: 8),
                    Text('${data['body']}'),
                    TextButton(
                      onPressed: () => PageUtils.launchURL(
                        BuildConfig.isPixel10
                          ? '${Constants.sourceCodeUrl}/releases/tag/${data['tag_name']}'
                          : '${Constants.sourceCodeUrl}/commits/main',
                      ),
                      child: Text(
                        BuildConfig.isPixel10 ? '查看发布说明' : '点此查看完整更新(即commit)内容',
                        style: TextStyle(color: colorScheme.primary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              if (isAuto)
                TextButton(
                  onPressed: () {
                    SmartDialog.dismiss();
                    GStorage.setting.put(
                      SettingBoxKey.skipVersion,
                      data['tag_name'],
                    );
                  },
                  child: Text(
                    '不再提醒',
                    style: TextStyle(color: colorScheme.outline),
                  ),
                ),
              TextButton(
                onPressed: SmartDialog.dismiss,
                child: Text(
                  '取消',
                  style: TextStyle(color: colorScheme.outline),
                ),
              ),
              if (Platform.isWindows) ...[
                downloadBtn('zip', ext: 'zip'),
                downloadBtn('exe', ext: 'exe'),
              ] else if (Platform.isLinux) ...[
                downloadBtn('rpm', ext: 'rpm'),
                downloadBtn('deb', ext: 'deb'),
                downloadBtn('targz', ext: 'tar.gz'),
              ] else if (Platform.isAndroid) ...[
                if (bestAsset != null)
                  downloadBtn(
                    '下载 APK (${bestAsset['name']})',
                    url: bestAsset['browser_download_url'],
                  )
                else
                  downloadBtn('Github'),
              ] else
                downloadBtn('Github'),
            ],
          );
        },
      );
    } catch (e) {
      if (kDebugMode) debugPrint('failed to check update: $e');
    }
  }

  // 下载适用于当前系统的安装包
  static Future<void> onDownload(Map data, {String? ext, String? url}) async {
    SmartDialog.dismiss();
    if (url != null) {
      PageUtils.launchURL(url);
      return;
    }
    try {
      void download(String plat) {
        if (data['assets'].isNotEmpty) {
          for (Map<String, dynamic> i in data['assets']) {
            final String name = i['name'];
            if (name.contains(plat) &&
                (ext == null || ext.isEmpty ? true : name.endsWith(ext))) {
              PageUtils.launchURL(i['browser_download_url']);
              return;
            }
          }
          throw UnsupportedError('platform not found: $plat');
        }
      }

      if (Platform.isAndroid) {
        // 获取设备信息
        AndroidDeviceInfo androidInfo = await DeviceInfoPlugin().androidInfo;
        // [arm64-v8a]
        download(androidInfo.supportedAbis.first);
      } else {
        download(Platform.operatingSystem);
      }
    } catch (e) {
      if (kDebugMode) debugPrint('download error: $e');
      PageUtils.launchURL('${Constants.sourceCodeUrl}/releases/latest');
    }
  }

  static Future<Map<String, dynamic>?> _findBestAsset(Map data) async {
    final List assets = data['assets'] ?? [];
    if (assets.isEmpty) return null;

    if (Platform.isAndroid) {
      final AndroidDeviceInfo androidInfo =
          await DeviceInfoPlugin().androidInfo;
      final List<String> abis = androidInfo.supportedAbis;
      for (final String abi in abis) {
        final asset = assets.firstWhereOrNull(
          (e) => e['name'].toString().toLowerCase().contains(abi.toLowerCase()),
        );
        if (asset != null) return asset;
      }
      // fallback to universal if available
      return assets.firstWhereOrNull(
        (e) => e['name'].toString().toLowerCase().contains('universal'),
      );
    }
    return null;
  }
}
