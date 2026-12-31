"""Disposable AVD only: a committed toggle, cold restart, metrics and launch intents."""
from pathlib import Path
import re
import subprocess
import sys
import time
from xml.etree import ElementTree

out = Path(sys.argv[1])
pkg = 'io.github.treedllycoder.pilipixel10'
base = pkg + '/com.example.pilinara.'


def adb(*args):
    return subprocess.check_output(['adb', *args], timeout=35).decode().strip()


def wait_for(text, checked=None):
    until = time.monotonic() + 42
    path = '/sdcard/pixel-settings.xml'
    while time.monotonic() < until:
        try:
            adb('shell', 'rm', '-f', path)
            adb('shell', 'uiautomator', 'dump', path)
            tree = ElementTree.fromstring(adb('shell', 'cat', path))
            for n in tree.iter('node'):
                if n.get('package') != pkg:
                    continue
                if re.search(text, n.get('text', '') + ' ' + n.get('content-desc', '')):
                    if checked is None or (n.get('checkable') == 'true' and
                                           n.get('checked') == checked and n.get('enabled') == 'true'):
                        return n
        except (subprocess.SubprocessError, ElementTree.ParseError):
            pass
        time.sleep(.4)
    raise RuntimeError(f'Missing {text}, expected checked={checked}')


def activity_record():
    data = adb('shell', 'dumpsys', 'activity', 'activities')
    results = re.findall(r'ActivityRecord\{(\w+) u\d+ ' + re.escape(base + 'MainActivity'), data)
    if not results:
        raise RuntimeError('MainActivity not in task')
    return results[0]


def shortcut(target):
    adb('shell', 'am', 'start', '-W', '-f', '0x10008000', '-a', 'android.intent.action.VIEW',
        '-d', 'pilipixel-shortcut://' + target, '-n', base + 'PixelShortcutActivity')


def run():
    for before, after, night, scale in [('true', 'false', 'no', '1.0'), ('false', 'true', 'yes', '2.0')]:
        adb('shell', 'am', 'force-stop', pkg)
        adb('shell', 'cmd', 'uimode', 'night', night)
        adb('shell', 'settings', 'put', 'system', 'font_scale', scale)
        adb('logcat', '-c')
        adb('shell', 'am', 'start', '-W', '-n', base + 'MainActivity',
            '-a', 'android.intent.action.VIEW', '-d', 'bilibili://main/pixel-ci/settings')
        node = wait_for('搜索建议', before)
        (out / f'home-settings-{scale}.png').write_bytes(subprocess.check_output(
            ['adb', 'exec-out', 'screencap', '-p'], timeout=10))
        x1, y1, x2, y2 = map(int, re.findall(r'\d+', node.attrib['bounds']))
        adb('shell', 'input', 'tap', str((x1+x2)//2), str((y1+y2)//2))
        wait_for('搜索建议', after)
        adb('shell', 'input', 'keyevent', 'BACK')
        wait_for('首页|推荐|我的')
        for _ in range(15):
            if 'PiliPixelSettings PASS before=' + before in adb('logcat', '-d', '-s', 'flutter:I'):
                break
            time.sleep(.5)
        else:
            raise RuntimeError('No preference readback after return')
        print('Settings write, readback, native frame sample and Back PASS', scale)
    adb('shell', 'am', 'force-stop', pkg)
    adb('shell', 'settings', 'put', 'system', 'font_scale', '1.0')
    shortcut('search')
    wait_for('大家都在搜|完整榜单|搜索发现')
    record = activity_record()
    adb('shell', 'input', 'keyevent', 'HOME')
    shortcut('search')
    wait_for('大家都在搜|完整榜单|搜索发现')
    assert activity_record() == record, 'Shortcut replaced the existing Flutter activity'
    for target in ['history', 'favorites', 'following']:
        shortcut(target)
        wait_for('登录')
        assert activity_record() == record, target
        adb('shell', 'input', 'keyevent', 'BACK')
        wait_for('大家都在搜|完整榜单|搜索发现')
    print('Cold search, warm reuse and signed-out account gates PASS')


if __name__ == '__main__':
    if adb('emu', 'avd', 'name').splitlines()[0] != 'Smoke':
        raise SystemExit('Requires a disposable emulator')
    try:
        run()
    except Exception:
        (out / 'offline.png').write_bytes(subprocess.check_output(['adb', 'exec-out', 'screencap', '-p']))
        subprocess.run(['adb', 'logcat', '-d', '-t', '50', '-s', 'AndroidRuntime:E', 'flutter:I'])
        raise
