import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:PiliPlus/utils/pixel_search_preferences.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

final searchPreferencesEntry = NormalModel(
  title: '搜索偏好',
  // SettingsSearchPage indexes the same model, including the five old names.
  subtitle: SearchPreference.values.map((field) => field.label).join('、'),
  leading: const Icon(Icons.search),
  getTrailing: (_) => const Icon(Icons.chevron_right),
  onTap: (context, _) async {
    if (PixelSearchPreferences.shared.saving) {
      SmartDialog.showToast('上一项仍在保存，请稍后再试');
      return;
    }
    FocusScope.of(context).unfocus();
    if (PixelRuntime.enabled && await PixelSearchPreferences.shared.open(
      Theme.of(context).colorScheme, haptics: Pref.feedBackEnable,
    )) return;
    if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) return;
    Get.to(() => const _SearchPreferencesFallback());
  },
);

class _SearchPreferencesFallback extends StatelessWidget {
  const _SearchPreferencesFallback();

  @override
  Widget build(BuildContext context) => SimpleScaffold(
    appBar: AppBar(title: const Text('搜索偏好')),
    body: SafeArea(
      child: ListView(
        children: [
          for (final field in SearchPreference.values)
            SwitchModel(
              title: field.label,
              setKey: field.key,
              defaultVal: field.current,
              commit: (value) async {
                final ok = await PixelSearchPreferences.shared.commit(field, value);
                if (!ok) SmartDialog.showToast('保存失败，请重试');
                return ok;
              },
            ).widget,
        ],
      ),
    ),
  );
}
