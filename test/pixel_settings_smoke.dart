import 'dart:async';

import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:PiliPlus/utils/pixel_search_preferences.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:flutter/widgets.dart';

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
    await resumed.future.timeout(const Duration(seconds: 85));
    await PixelRuntime.inspect();
    if (SearchPreference.suggestion.current == before ||
        !PixelRuntime.conditions.contains('搜索偏好　首帧提交')) {
      throw StateError('Native setting write or metrics missing');
    }
    debugPrint('PiliPixelSettings PASS before=$before');
  } finally {
    listener.dispose();
  }
}
