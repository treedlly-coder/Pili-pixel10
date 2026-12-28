"""Prepare the pinned video package before pub get, without editing the shared pub cache."""
from pathlib import Path
import re
import subprocess
import tempfile

REV = '86f0ffe6e69a84066a09a5a525f1410a0b20bc79'
ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / '.pixel' / 'media_kit_video'


def trim(source):
    spec = source / 'pubspec.yaml'
    yaml, count = re.subn(r'^  screen_brightness_\w+:.*\n', '', spec.read_text(encoding='utf8'), flags=re.M)
    if count != 3:
        raise RuntimeError('Review updated video package dependencies')
    spec.write_text(yaml, encoding='utf8')
    # PiliPixel supplies its own controls. Disable the optional upstream
    # Material brightness gesture and its plugin access, not the video engine.
    file = source / 'lib/media_kit_video_controls/src/controls/material.dart'
    code = file.read_text(encoding='utf8')
    code = re.sub(r"^import 'package:screen_brightness_platform_interface/.*?';\n", '', code, flags=re.M)
    code, callbacks = re.subn(r'    // package:screen_brightness\n    Future\.microtask\(\(\) async \{.*?\n    \}\);\n', '', code, flags=re.S)
    code, setter = re.subn(r'    // package:screen_brightness\n    try \{.*?\n    \} catch \(_\) \{\}\n', '', code, flags=re.S)
    code = code.replace('brightnessGesture: true,', 'brightnessGesture: false,')
    if callbacks != 2 or setter != 1 or 'ScreenBrightnessPlatform' in code:
        raise RuntimeError('Review updated stock controls')
    file.write_text(code, encoding='utf8')


def main():
    if DEST.exists():
        if (DEST / '.pixel-revision').read_text().strip() != REV:
            raise RuntimeError('Unexpected local video package revision')
        return
    DEST.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=DEST.parent) as tmp:
        def git(*args):
            subprocess.run(['git', *args], check=True, cwd=tmp)
        git('init', '-q')
        git('fetch', '--depth=1', '--no-tags', 'https://github.com/Starfallan/media-kit.git', REV)
        git('checkout', REV, '--', 'media_kit_video')
        package = Path(tmp) / 'media_kit_video'
        trim(package)
        (package / '.pixel-revision').write_text(REV)
        package.rename(DEST)


if __name__ == '__main__':
    main()
