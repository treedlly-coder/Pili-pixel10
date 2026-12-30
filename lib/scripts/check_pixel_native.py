"""Exercise the actual Compose window on the offline test device."""
from pathlib import Path
import re
import subprocess
import sys
import time
from xml.etree import ElementTree

run, folder, version = sys.argv[1:]
package = 'io.github.treedllycoder.pilipixel10'


def adb(*args):
    return subprocess.check_output(['adb', *args], timeout=12)


def wait_for(pattern, *, returning=False):
    last = ''
    for _ in range(6):
        try:
            adb('shell', 'rm', '-f', '/sdcard/native.xml')
            adb('shell', 'uiautomator', 'dump', '/sdcard/native.xml')
            last = adb('shell', 'cat', '/sdcard/native.xml').decode()
            if not returning or '复制完整性能记录' not in last:
                for n in ElementTree.fromstring(last).iter('node'):
                    if n.get('package') == package and re.search(
                        pattern, n.get('content-desc', '') + ' ' + n.get('text', '')
                    ):
                        return n, last
        except (subprocess.SubprocessError, ElementTree.ParseError):
            pass
        time.sleep(.5)
    print('Missing', pattern, 'screen length', len(last))
    (Path(folder) / 'offline.png').write_bytes(adb('exec-out', 'screencap', '-p'))
    subprocess.run(['adb', 'logcat', '-d', '-t', '40', '-s', 'AndroidRuntime:E', 'flutter:I'])
    raise SystemExit(1)


def tap(node):
    x1, y1, x2, y2 = map(int, re.findall(r'\d+', node.attrib['bounds']))
    adb('shell', 'input', 'tap', str((x1 + x2) // 2), str((y1 + y2) // 2))


_, xml = wait_for('本次运行性能')
assert '复制完整性能记录' in xml and f'PiliPixel {version}' in xml
# The earlier clipboard assertion triggers a transient system preview. Capture
# the unobscured app after it expires, outside all startup and player timers.
time.sleep(6)
(Path(folder) / f'home-native-{run}.png').write_bytes(adb('exec-out', 'screencap', '-p'))
if run == '1':
    tap(wait_for('收起设备状态')[0])
    tap(wait_for('展开设备状态')[0])
    tap(wait_for('复制设备状态')[0])
    wait_for('收起设备状态')
adb('shell', 'input', 'keyevent', 'BACK')
wait_for('首页|推荐|我的', returning=True)
print(f'Native Compose report and Flutter return PASS {run}')
