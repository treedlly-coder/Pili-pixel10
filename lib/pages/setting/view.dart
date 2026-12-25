import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/http/login.dart';
import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/pages/about/view.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:PiliPlus/pages/setting/common_setting.dart';
import 'package:PiliPlus/pages/setting/dynamics_setting.dart';
import 'package:PiliPlus/pages/setting/reply_setting.dart';
import 'package:PiliPlus/pages/setting/widgets/multi_select_dialog.dart';
import 'package:PiliPlus/pages/webdav/view.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class _SettingsModel {
  final SettingType type;
  final String? subtitle;
  final Icon icon;

  const _SettingsModel({
    required this.type,
    this.subtitle,
    required this.icon,
  });
}

class SettingPage extends StatefulWidget {
  const SettingPage({super.key});

  @override
  State<SettingPage> createState() => _SettingPageState();
}

class _SettingPageState extends State<SettingPage> {
  late SettingType _type = .privacySetting;
  final RxBool _noAccount = Accounts.account.isEmpty.obs;
  late bool _isPortrait;
  late ThemeData theme;

  static const _groups = <(String, List<_SettingsModel>)>[
    ('内容与互动', [
      _SettingsModel(
        type: .recommendSetting,
        subtitle: '推荐来源、刷新、过滤器',
        icon: Icon(Icons.explore_outlined),
      ),
      _SettingsModel(
        type: .dynamicsSetting,
        subtitle: '动态展示、关键词过滤、屏蔽用户、带货动态屏蔽',
        icon: Icon(CustomIcons.motion_photos_on_outlined),
      ),
      _SettingsModel(
        type: .replySetting,
        subtitle: '评论展示、过滤、屏蔽、记录等',
        icon: Icon(Icons.comment_outlined),
      ),
    ]),
    ('视频与播放', [
      _SettingsModel(
        type: .videoSetting,
        subtitle: '画质、音质、解码、缓冲、音频输出等',
        icon: Icon(Icons.video_settings_outlined),
      ),
      _SettingsModel(
        type: .playSetting,
        subtitle: '双击与长按、全屏、字幕、进度条等',
        icon: Icon(Icons.touch_app_outlined),
      ),
    ]),
    ('外观与偏好', [
      _SettingsModel(
        type: .styleSetting,
        subtitle: '主题、首页布局、界面缩放、图片、帧率',
        icon: Icon(Icons.style_outlined),
      ),
      _SettingsModel(
        type: .extraSetting,
        subtitle: '振动、搜索、收藏、AI、代理、更新',
        icon: Icon(Icons.extension_outlined),
      ),
    ]),
    ('账号与数据', [
      _SettingsModel(
        type: .privacySetting,
        subtitle: '账号、黑名单',
        icon: Icon(Icons.privacy_tip_outlined),
      ),
      _SettingsModel(
        type: .webdavSetting,
        icon: Icon(MdiIcons.databaseCogOutline),
      ),
    ]),
  ];
  static const _about = _SettingsModel(
    type: .about,
    icon: Icon(Icons.info_outline),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    theme = Theme.of(context);
    _isPortrait = MediaQuery.isPortraitOf(context);
  }

  @override
  Widget build(BuildContext context) {
    return SimpleScaffold(
      appBar: AppBar(
        title: _isPortrait ? const Text('设置') : Text(_type.title),
      ),
      body: ViewSafeArea(
        child: _isPortrait
            ? _buildList(theme)
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 4,
                    child: _buildList(theme),
                  ),
                  VerticalDivider(
                    width: 1,
                    color: theme.colorScheme.outline.withValues(alpha: 0.1),
                  ),
                  Expanded(
                    flex: 6,
                    child: switch (_type) {
                      .dynamicsSetting => const DynamicsSetting(
                        showAppBar: false,
                      ),
                      .replySetting => const ReplySetting(showAppBar: false),
                      .privacySetting ||
                      .recommendSetting ||
                      .videoSetting ||
                      .playSetting ||
                      .styleSetting ||
                      .extraSetting => CommonSetting(
                        settingType: _type,
                        showAppBar: false,
                      ),
                      .webdavSetting => const WebDavSettingPage(
                        showAppBar: false,
                      ),
                      .about => const AboutPage(showAppBar: false),
                    },
                  ),
                ],
              ),
      ),
    );
  }

  @override
  void dispose() {
    _noAccount.close();
    super.dispose();
  }

  void _toPage(SettingType type) {
    if (_isPortrait) {
      Get.to(
        () => switch (type) {
          .dynamicsSetting => const DynamicsSetting(),
          .replySetting => const ReplySetting(),
          .privacySetting ||
          .recommendSetting ||
          .videoSetting ||
          .playSetting ||
          .styleSetting ||
          .extraSetting => CommonSetting(settingType: type),
          .webdavSetting => const WebDavSettingPage(),
          .about => const AboutPage(),
        },
      );
    } else {
      _type = type;
      setState(() {});
    }
  }

  Color _getTileColor(ThemeData theme, SettingType type) =>
      !_isPortrait && type == _type
      ? theme.colorScheme.secondaryContainer
      : theme.colorScheme.surfaceContainerLow;

  Widget _buildList(ThemeData theme) {
    final padding = MediaQuery.viewPaddingOf(context);
    TextStyle titleStyle = theme.textTheme.titleMedium!;
    TextStyle subTitleStyle = theme.textTheme.bodySmall!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return ListView(
      padding: EdgeInsets.fromLTRB(15, 6, 15, padding.bottom + 40),
      children: [
        _buildSearchItem(theme),
        for (final (heading, items) in _groups) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Semantics(
              header: true,
              child: Text(
                heading,
                style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary),
              ),
            ),
          ),
          for (final (index, item) in items.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Material(
                color: _getTileColor(theme, item.type),
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(index == 0 ? 24 : 6),
                  bottom: Radius.circular(index == items.length - 1 ? 24 : 6),
                ),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  onTap: () => _toPage(item.type),
                  leading: CircleAvatar(
                    radius: 20,
                    backgroundColor: index.isEven ? theme.colorScheme.primaryContainer : theme.colorScheme.tertiaryContainer,
                    foregroundColor: index.isEven ? theme.colorScheme.onPrimaryContainer : theme.colorScheme.onTertiaryContainer,
                    child: item.icon,
                  ),
                  title: Text(item.type.title, style: titleStyle),
                  subtitle: item.subtitle == null
                      ? null
                      : Text(item.subtitle!, style: subTitleStyle),
                  trailing: const Icon(Icons.chevron_right_rounded),
                ),
              ),
            ),
        ],
        const SizedBox(height: 12),
        ListTile(
          onTap: () => LoginPageController.switchAccountDialog(context),
          leading: const Icon(Icons.switch_account_outlined),
          title: Text('切换账号', style: titleStyle),
        ),
        Obx(
          () => _noAccount.value
              ? const SizedBox.shrink()
              : ListTile(
                  leading: const Icon(Icons.logout_outlined),
                  onTap: () => _logoutDialog(context),
                  title: Text('退出登录', style: titleStyle),
                ),
        ),
        ListTile(
          tileColor: _getTileColor(theme, _about.type),
          onTap: () => _toPage(_about.type),
          leading: _about.icon,
          title: Text(_about.type.title, style: titleStyle),
        ),
      ],
    );
  }

  Future<void> _removeAccounts(Set<LoginAccount> accounts) async {
    await Accounts.deleteAll(accounts);
    if (mounted) _noAccount.value = Accounts.account.isEmpty;
  }

  static Future<LoginAccount?> _logoutWrapper(LoginAccount account) async {
    try {
      final res = await LoginHttp.logout(account);
      return res.isSuccess ? account : null;
    } catch (e, s) {
      Utils.reportError(e, s);
      return null;
    }
  }

  Future<void> _logoutDialog(BuildContext context) async {
    final result = await showDialog<Set<LoginAccount>>(
      context: context,
      builder: (context) => MultiSelectDialog<LoginAccount>(
        title: '选择要登出的账号uid',
        initValues: const Iterable.empty(),
        values: {
          for (final i in Accounts.account.values) i: i.mid.toString(),
        },
      ),
    );
    if (!context.mounted || result == null || result.isEmpty) return;

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('提示'),
          content: Text(
            "确认要退出以下账号登录吗\n\n${result.map((i) => i.mid).join('\n')}",
          ),
          actions: [
            TextButton(
              onPressed: Get.back,
              child: Text(
                '点错了',
                style: TextStyle(color: theme.colorScheme.outline),
              ),
            ),
            TextButton(
              onPressed: () {
                Get.back();
                _removeAccounts(result);
              },
              child: Text(
                '仅登出',
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
            TextButton(
              onPressed: () async {
                SmartDialog.showLoading();
                final res = await Future.wait(result.map(_logoutWrapper));
                SmartDialog.dismiss();
                final logoutAccounts = res.nonNulls.toSet();
                if (logoutAccounts.isEmpty) {
                  SmartDialog.showToast('所选账号均退出登录失败');
                } else {
                  Get.back();
                  _removeAccounts(logoutAccounts);
                  if (logoutAccounts.length != result.length) {
                    result.removeWhere(logoutAccounts.contains);
                    SmartDialog.showToast(
                      '账号 ${result.map((i) => i.mid).join(",")} 退出登录失败',
                    );
                  }
                }
              },
              child: const Text('确认'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSearchItem(ThemeData theme) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Material(
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: const BorderRadius.all(Radius.circular(50)),
      child: InkWell(
        onTap: () => Get.toNamed('/settingsSearch'),
        borderRadius: const BorderRadius.all(Radius.circular(50)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                HeroMode(
                  enabled: !MediaQuery.disableAnimationsOf(context),
                  child: const Hero(
                    tag: 'pixel-settings-search',
                    child: Icon(Icons.search_rounded, size: 21),
                  ),
                ),
                const Text(
                  '  搜索设置',
                  style: TextStyle(height: 1),
                  strutStyle: StrutStyle(height: 1, leading: 0),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
