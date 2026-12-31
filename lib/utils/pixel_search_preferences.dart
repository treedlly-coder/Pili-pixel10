import 'dart:async';

import 'package:PiliPlus/pages/home/controller.dart';
import 'package:PiliPlus/utils/pixel_theme.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' show ColorScheme;

/// Storage names are part of the existing Hive backup format. The native
/// contract is deliberately limited to these five booleans.
enum SearchPreference {
  suggestion(SettingBoxKey.searchSuggestion, '搜索建议'),
  history(SettingBoxKey.recordSearchHistory, '记录搜索历史'),
  trending(SettingBoxKey.enableHotKey, '大家都在搜'),
  discovery(SettingBoxKey.enableSearchRcmd, '搜索发现'),
  hint(SettingBoxKey.enableSearchWord, '搜索默认词');

  const SearchPreference(this.key, this.label);
  final String key;
  final String label;

  bool get current => switch (this) {
    .suggestion => Pref.searchSuggestion,
    .history => Pref.recordSearchHistory,
    .trending => Pref.enableTrending,
    .discovery => Pref.enableSearchRcmd,
    .hint => Pref.enableSearchWord,
  };

  static SearchPreference? decode(Object? key) {
    for (final field in values) {
      if (field.key == key) return field;
    }
    return null;
  }
}

typedef ReadSearchPreference = bool Function(SearchPreference field);
typedef SaveSearchPreference = Future<void> Function(SearchPreference field, bool value);

final class PixelSearchPreferences {
  PixelSearchPreferences({required this.read, required this.save});

  static final shared = PixelSearchPreferences(
    read: (field) => field.current,
    save: (field, value) async {
      await GStorage.setting.put(field.key, value);
      if (field == SearchPreference.hint && Get.isRegistered<HomeController>()) {
        final home = Get.find<HomeController>();
        if (home.isClosed) return;
        home.enableSearchWord = value;
        if (value) {
          home.lateCheckSearchAt = DateTime.now().millisecondsSinceEpoch;
          unawaited(home.querySearchDefault().whenComplete(() {
            if (!home.isClosed && !home.enableSearchWord) home.defaultSearch.value = '';
          }));
        } else {
          home.defaultSearch.value = '';
        }
      }
    },
  );

  final ReadSearchPreference read;
  final SaveSearchPreference save;
  static const channel = MethodChannel('PiliPixel/searchPreferences.v1');
  String? _session;
  bool _saving = false;
  int _sequence = 0;

  Map<String, bool> get snapshot => {
    for (final field in SearchPreference.values) field.key: read(field),
  };

  Future<bool> commit(SearchPreference field, bool value) async {
    if (_saving) return false;
    _saving = true;
    try {
      await save(field, value);
      return read(field) == value;
    } catch (_) {
      return false;
    } finally {
      _saving = false;
    }
  }

  Future<Object?> _receive(MethodCall call) async {
    final id = _session;
    if (id == null) return null;
    final data = call.arguments;
    if (call.method == 'closed' && data == id) {
      _session = null;
      return null;
    }
    if (call.method != 'change' || data is! Map || data.length != 3 ||
        data['session'] != id) return null;
    final field = SearchPreference.decode(data['key']);
    final value = data['value'];
    if (field == null || value is! bool || _saving) return null;
    if (!await commit(field, value) || _session != id) return null;
    return snapshot;
  }

  Future<bool> open(ColorScheme colors, {required bool haptics}) async {
    // A second tap shouldn't open the fallback page behind the native window.
    if (_session != null) return true;
    if (_saving) return false;
    final id = '${DateTime.now().microsecondsSinceEpoch}-${++_sequence}';
    _session = id;
    channel.setMethodCallHandler(_receive);
    try {
      if (await channel.invokeMethod<bool>('open', {
        'session': id,
        'values': snapshot,
        'haptics': haptics,
        ...pixelWindowTheme(colors),
      }) == true) return true;
    } on Exception {
      // Android is unavailable. The fallback uses the same commit path.
    }
    if (_session == id) _session = null;
    return false;
  }
}
