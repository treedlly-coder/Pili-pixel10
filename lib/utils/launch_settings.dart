import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/common/dynamic/up_panel_position.dart';
import 'package:PiliPlus/models/common/bar_hide_type.dart';
import 'package:PiliPlus/models/common/dynamic/dynamic_badge_mode.dart';
import 'package:PiliPlus/models/common/home_tab_type.dart';
import 'package:PiliPlus/models/common/msg/msg_unread_type.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/models/common/theme/theme_type.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flex_seed_scheme/flex_seed_scheme.dart' show FlexSchemeVariant;
import 'package:get/get.dart' show Transition;

/// Older backups can contain retired indices or an empty tab list. Validate at
/// both entry points before HomeController or the theme reads the raw values.
/// Return only repairs so a normal startup doesn't perform a disk write.
Map<String, Object> launchSettingRepairs(
  bool Function(String) contains,
  Object? Function(String) read,
) {
  final changes = <String, Object>{};
  void order(String key, int length, {bool allowEmpty = false}) {
    if (!contains(key)) return;
    final raw = read(key);
    final items = <int>{
      if (raw is List)
        for (final value in raw)
          if (value is int && value >= 0 && value < length) value,
    };
    if (items.isEmpty && !(allowEmpty && raw is List && raw.isEmpty)) {
      changes[key] = List<int>.generate(length, (i) => i);
    } else if (raw is! List || items.length != raw.length) {
      changes[key] = items.toList();
    }
  }

  void choice(String key, List<Enum> options, Enum fallback) {
    if (!contains(key)) return;
    final value = read(key);
    if (value is! int || value < 0 || value >= options.length) {
      changes[key] = fallback.index;
    }
  }

  order(SettingBoxKey.navBarSort, NavigationBarType.values.length);
  order(SettingBoxKey.tabBarSort, HomeTabType.values.length);
  order(SettingBoxKey.msgUnReadTypeV2, MsgUnReadType.values.length, allowEmpty: true);
  choice(SettingBoxKey.defaultHomePage, NavigationBarType.values, NavigationBarType.home);
  choice(SettingBoxKey.defaultDynamicType,
      DynamicsTabType.values.take(4).toList(), DynamicsTabType.all);
  choice(SettingBoxKey.upPanelPosition, UpPanelPosition.values, UpPanelPosition.leftFixed);
  choice(SettingBoxKey.themeMode, ThemeType.values, ThemeType.system);
  choice(SettingBoxKey.pageTransition, Transition.values, Transition.native);
  choice(SettingBoxKey.schemeVariant, FlexSchemeVariant.values, FlexSchemeVariant.material3Legacy);
  choice(SettingBoxKey.barHideType, BarHideType.values, BarHideType.sync);
  for (final key in [SettingBoxKey.dynamicBadgeMode, SettingBoxKey.msgBadgeMode]) {
    choice(key, DynamicBadgeMode.values, DynamicBadgeMode.number);
  }
  if (contains(SettingBoxKey.uiScale)) {
    final value = read(SettingBoxKey.uiScale);
    if (value is! num || !value.isFinite || value < 0.5 || value > 2) {
      changes[SettingBoxKey.uiScale] = 1.0;
    } else if (value is! double) {
      changes[SettingBoxKey.uiScale] = value.toDouble();
    }
  }
  return changes;
}
