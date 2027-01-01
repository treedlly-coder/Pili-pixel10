"""Fail CI if a retired Android dependency or entry point returns."""
from pathlib import Path
import re
from xml.etree import ElementTree

retired = set("""
media_kit media_kit_video media_kit_libs_android_video pixel_volume
flutter_displaymode webdav_client flutter_markdown_plus flutter_markdown_plus_latex
font_awesome_flutter audio_service_win audio_service_mpris ffi nativeapi nm permission_handler_apple
screen_retriever tray_manager webview_all_linux webview_platform_interface
win32 window_manager
""".split())
manifest = ElementTree.parse('android/app/src/main/AndroidManifest.xml')
for tag in manifest.findall('uses-permission'):
    name = tag.get('{http://schemas.android.com/apk/res/android}name', '')
    if name in {'android.permission.READ_MEDIA_AUDIO', 'android.permission.READ_MEDIA_VIDEO'}:
        raise SystemExit(name)
deps = set(re.findall(r'^  (\w+):', Path('pubspec.yaml').read_text(), re.M))
if deps & retired:
    raise SystemExit(sorted(deps & retired))
for path in Path('lib').rglob('*.dart'):
    code = path.read_text()
    if set(re.findall(r"^import 'package:([^/]+)/", code, re.M)) & retired:
        raise SystemExit(f'retired import in {path}')
    if re.search(r'(?i)webdavSetting|AiChatController|aiConclusion|onChangeAnonymity|MineController\.anonymity|/aiSetting|无痕|/view/conclusion/get', code):
        raise SystemExit(f'retired feature in {path}')
    if 'mpvAnime4KShaders' in code:
        raise SystemExit(f'retired shader list in {path}')
    if 'isAlwaysOnTop' in code or 'setAlwaysOnTop' in code:
        raise SystemExit(f'retired desktop pin control in {path}')
    if 'FontUtils.' in code or '/fontSetting' in code:
        raise SystemExit(f'retired font control in {path}')
print('Android dependencies, permissions and font entry points checked')
