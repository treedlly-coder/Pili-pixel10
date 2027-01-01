import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo;
import 'package:PiliPlus/pages/my_reply/view.dart';
import 'package:PiliPlus/pages/search/controller.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/parse_int.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart' show Box;

abstract final class ConfigArchive {
  static const String metaFileName = 'meta.json';
  static const String settingFileName = 'setting.json';
  static const String accountFileName = 'account.json';
  static const String blacklistFileName = 'blacklist.json';
  static const String replyFileName = 'reply.json';
  static const String searchFileName = 'search.json';

  static const String _type = 'data_archive';

  /// 归档格式版本
  static const int _majorVersion = 0x0001;
  static const int _minorVersion = 0x0001;

  /// 搜索历史的存储 key
  static const String _searchCacheKey = 'cacheList';

  /// 解压后总大小上限
  static const int _maxTotalBytes = 64 * 1024 * 1024;

  static void export(OutputStream stream) {
    final zip = ZipEncoder()..startEncode(stream);
    final hashes = <String, String>{};
    void add(String name, String json) {
      final bytes = utf8.encode(json);
      hashes[name] = sha256.convert(bytes).toString();
      zip.add(ArchiveFile.bytes(name, bytes));
    }

    add(settingFileName, GStorage.exportAllSettings());
    add(accountFileName, _exportAccount());
    add(blacklistFileName, _exportBlacklist());
    final reply = _exportReply();
    if (reply != null) add(replyFileName, reply);
    add(searchFileName, _exportSearch());
    zip
      ..add(ArchiveFile.string(metaFileName, _buildMeta(hashes)))
      ..endEncode();
  }

  // Check every declared entry before replacing any local record. Older
  // exports have a manifest but no hashes and remain importable.
  static Map<String, dynamic> checkedPayloads(Archive archive, Map meta) {
    const names = {
      settingFileName, accountFileName, blacklistFileName,
      replyFileName, searchFileName,
    };
    const bad = FormatException('备份文件缺失或损坏，请重新导出');
    final declared = meta['files'];
    final hashes = meta['sha256'];
    final format = _parseFormat(meta['formatVersion']);
    if (declared is! List || declared.isEmpty ||
        declared.toSet().length != declared.length ||
        declared.any((name) => name is! String) ||
        (format != null && format.major == _majorVersion &&
            format.minor >= 1 && hashes is! Map) ||
        (hashes != null && hashes is! Map)) {
      throw bad;
    }
    final actual = archive.files.map((file) => file.name).toSet();
    if (actual.length != archive.files.length ||
        !actual.containsAll(declared) ||
        actual.intersection(names).any((name) => !declared.contains(name))) {
      throw bad;
    }
    final values = <String, dynamic>{};
    for (final name in names.where(declared.contains)) {
      final file = archive.find(name)!;
      final bytes = file.content;
      if (bytes.length != file.size ||
          hashes is Map && hashes[name] != sha256.convert(bytes).toString()) {
        throw bad;
      }
      values[name] = jsonDecode(utf8.decode(bytes));
      file.closeSync();
      if (values[name] == null) throw bad;
    }
    if (values.isEmpty) throw bad;
    return values;
  }

  static Future<String?> import(
    Uint8List bytes, {
    required Future<bool> Function(String warning) onWarning,
  }) async {
    if (bytes.length > _maxTotalBytes) {
      throw UnsupportedError('数据包过大');
    }

    final archive = ZipDecoder().decodeBytes(bytes);

    // Enforce the size limit before decoding metadata or applying any part.
    var totalBytes = 0;
    for (final file in archive.files) {
      if (file.size < 0) throw const FormatException('备份文件长度无效');
      totalBytes += file.size;
      if (totalBytes > _maxTotalBytes) throw UnsupportedError('数据包过大');
    }

    // 校验 meta
    final metaFile = archive.find(metaFileName);
    if (metaFile == null) {
      throw UnsupportedError('不是有效的数据包（缺少 $metaFileName）');
    }
    final metaBytes = metaFile.content;
    if (metaBytes.length != metaFile.size) throw const FormatException('备份清单长度无效');
    final meta = jsonDecode(utf8.decode(metaBytes));
    if (meta is! Map || meta['type'] != _type) {
      throw UnsupportedError('不是有效的数据包');
    }

    // 校验 formatVersion
    final format = _parseFormat(meta['formatVersion']);
    if (format == null) {
      throw UnsupportedError('不是有效的数据包（缺少合法的 formatVersion）');
    }
    if (format.major > _majorVersion) {
      throw UnsupportedError('数据包格式过新（${format.toVersionString()}），请升级应用后再导入');
    }

    final data = checkedPayloads(archive, meta);
    final settings = data[settingFileName] as Map<String, dynamic>?;
    if (settings != null) {
      if (settings[GStorage.setting.name] is! Map ||
          settings[GStorage.video.name] is! Map) {
        throw const FormatException('设置数据格式不正确');
      }
      if (settings.containsKey(GStorage.localCache.name)) {
        GStorage.decodeLocalSettings(settings[GStorage.localCache.name]);
      }
    }
    final accounts = data.containsKey(accountFileName)
        ? Accounts.decodeAccounts(data[accountFileName]) : null;
    final black = data.containsKey(blacklistFileName)
        ? Set<int>.from(data[blacklistFileName]) : null;
    final history = data.containsKey(searchFileName)
        ? List<String>.from(data[searchFileName]) : null;
    final replies = data.containsKey(replyFileName)
        ? MyReply.json2ReplyProto(data[replyFileName]) : null;
    if (replies != null && (replies.containsKey('null') ||
        replies.length != (data[replyFileName] as List).length)) {
      throw const FormatException('评论数据格式不正确');
    }

    final warning = _warningOf(meta);
    if (warning != null && !await onWarning(warning)) {
      return null;
    }

    // Keep only the affected keys in memory until the final write succeeds.
    final undo = <Future<void> Function()>[];
    void remember<T>(Box<T> box, [Iterable<dynamic>? keys]) {
      final before = keys == null ? box.toMap() : <dynamic, T>{
        for (final key in keys)
          if (box.containsKey(key)) key: box.get(key) as T,
      };
      undo.add(() async {
        final added = (keys ?? box.keys)
            .where((key) => !before.containsKey(key)).toList();
        await box.putAll(before);
        await box.deleteAll(added);
      });
    }

    try {
      if (settings != null) {
        remember(GStorage.setting);
        remember(GStorage.video);
        remember(GStorage.localCache, GStorage.exportableLocalCacheKeys);
        await GStorage.importAllJsonSettings(settings);
      }
      if (black != null) {
        remember(GStorage.localCache, [LocalCacheKey.blackMids]);
        await GStorage.localCache.put(LocalCacheKey.blackMids, black);
      }
      final box = GStorage.reply;
      if (replies != null && box != null) {
        remember(box, replies.keys);
        await box.putAll(replies);
      }
      if (history != null) {
        remember(GStorage.historyWord, [_searchCacheKey]);
        await GStorage.historyWord.put(_searchCacheKey, history);
      }
      if (accounts != null) {
        final before = Accounts.decodeAccounts(jsonDecode(_exportAccount()));
        undo.add(() => Accounts.importAccounts(before));
        await Accounts.importAccounts(accounts);
      }
    } catch (_) {
      var restored = true;
      for (final restore in undo.reversed) {
        try {
          await restore();
        } catch (_) {
          restored = false;
        }
      }
      return restored ? '导入失败，已还原原有数据' : '导入失败，部分数据无法还原，请核对设备空间及备份';
    }
    if (black != null && !identical(GlobalData().blackMids, black)) {
      GlobalData().blackMids
        ..clear()
        ..addAll(black);
    }
    if (history != null && Get.isRegistered<BaseSearchController>()) {
      Get.find<BaseSearchController>().historyList.assignAll(history);
    }
    return replies != null && GStorage.reply == null
        ? '已导入其他数据，历史评论未启用，未恢复评论' : '';
  }

  /// 生成合并警告
  static String? _warningOf(Map meta) {
    final warnings = StringBuffer();

    final format = _parseFormat(meta['formatVersion']);
    if (format != null &&
        format.major == _majorVersion &&
        format.minor > _minorVersion) {
      warnings.writeln('此数据包使用更新的归档格式（${format.toVersionString()}），部分数据可能无法识别');
    }

    final sourceApp = meta['appName'];
    final preview = BuildConfig.isPixel10 && sourceApp == 'Pili-pixel10';
    if (preview) {
      warnings.writeln('这是旧预览版的备份。请确认压缩包由你本人导出，再迁移至 PiliPixel。');
    } else if (sourceApp != Constants.appName) {
      warnings.writeln('此数据包来自「$sourceApp」，与当前应用不同，可能不完全兼容');
    }

    final packageCode = safeToInt(meta['versionCode']);
    if (packageCode != null && packageCode > BuildConfig.versionCode) {
      final versionName = meta['versionName'];
      warnings.writeln(
        '此数据包来自更新版本（v$versionName，构建号 $packageCode），'
        '当前应用较旧（v${BuildConfig.versionName}，构建号 ${BuildConfig.versionCode}），'
        '部分数据可能无法正确还原',
      );
    }
    return warnings.isEmpty ? null : warnings.toString();
  }

  /// 解析 [主, 次] 格式版本
  static VersionCode? _parseFormat(Object? value) {
    if (value is int) {
      return VersionCode(value);
    }
    return null;
  }

  static String _exportAccount() => jsonEncode(Accounts.account.toMap());

  static String _exportBlacklist() => jsonEncode(Pref.blackMids.toList());

  static String? _exportReply() {
    final box = GStorage.reply;
    if (box == null) return null;
    return jsonEncode(
      box.values.map((e) => ReplyInfo.fromBuffer(e).toProto3Json()).toList(),
    );
  }

  static String _exportSearch() {
    final list = GStorage.historyWord.get(_searchCacheKey);
    return jsonEncode(list ?? const <String>[]);
  }

  static String _buildMeta(Map<String, String> hashes) => jsonEncode({
    'type': _type,
    'formatVersion': const VersionCode.fromMajorMinor(
      _majorVersion,
      _minorVersion,
    ),
    'appName': Constants.appName,
    'versionCode': BuildConfig.versionCode,
    'versionName': BuildConfig.versionName,
    'commitHash': BuildConfig.commitHash,
    'buildTime': BuildConfig.buildTime,
    'platform': DeviceUtils.platformName,
    'exportTime': DateTime.now().toIso8601String(),
    'files': hashes.keys.toList(),
    'sha256': hashes,
  });
}

extension type VersionCode(int _version) {
  int get major => _version >>> 16;
  int get minor => _version & 0xFFFF;

  const VersionCode.fromMajorMinor(int major, int minor)
    : _version = (major << 16) | minor;

  String toVersionString() => '$major.$minor';
}
