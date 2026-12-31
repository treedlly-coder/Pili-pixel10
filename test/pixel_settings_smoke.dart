import 'dart:async';

import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:PiliPlus/utils/pixel_search_preferences.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

/// Invoked exclusively by the disposable emulator entry point. The second
/// cold launch must read the value saved by an actual tap in the first one.
Future<void> runSearchPreferencesCheck() async {
  final before = SearchPreference.suggestion.current;
  final resumed = Completer<void>();
  final listener = AppLifecycleListener(onResume: () {
    if (!resumed.isCompleted) resumed.complete();
  });
  try {
    final open = await PixelSearchPreferences.shared.open(
      ThemeUtils.theme.colorScheme, haptics: false,
    );
    if (!open) throw StateError('Native settings rejected');
    debugPrint('PiliPixelSettings READY before=$before');
    for (var i = 0; i < 600; i++) {
      if (SearchPreference.suggestion.current != before &&
          !PixelSearchPreferences.shared.saving) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final saved = SearchPreference.suggestion.current;
    if (saved == before || PixelSearchPreferences.shared.saving) {
      throw StateError('No completed write for native toggle');
    }
    debugPrint('PiliPixelSettings SAVED value=$saved');
    await resumed.future.timeout(const Duration(seconds: 85));
    await PixelRuntime.inspect();
    if (SearchPreference.suggestion.current == before ||
        !RegExp(r'搜索偏好　首帧提交 [0-9]+ ms').hasMatch(PixelRuntime.conditions)) {
      throw StateError('Native setting write or metrics missing');
    }
    final main = Get.find<MainController>();
    final home = main.homeController;
    main.applySearchHint(false);
    home.defaultSearch.value = 'late test response';
    await Future<void>.delayed(const Duration(milliseconds: 80));
    if (home.defaultSearch.value.isNotEmpty) throw StateError('Late search hint');
    final metrics = PixelRuntime.conditions.split('\n').firstWhere((line) => line.startsWith('搜索偏好'));
    debugPrint('PiliPixelSettings PASS before=$before $metrics');
  } finally {
    listener.dispose();
  }
}
