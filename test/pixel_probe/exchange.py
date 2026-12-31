"""One extra disposable AVD launch. No Bilibili credentials or production media."""
from base64 import b64decode
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import re
import subprocess
from threading import Thread
import time
from xml.etree import ElementTree


package = 'io.github.treedllycoder.pilipixel10'
fixtures = Path('test/pixel_emulator.dart').read_text()
assets = {
    'clip.mp4': ('video/mp4', b64decode(re.search(r"const _clip = '([^']+)';", fixtures)[1], validate=True)),
    'audio.m4a': ('audio/mp4', b64decode(re.search(r"const _silence = '([^']+)';", fixtures)[1], validate=True)),
}
tracks = {f'/{feed}/{name}': item for feed in ('home', 'following') for name, item in assets.items()}
served = set()


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path not in tracks:
            self.send_error(404)
            return
        mime, data = tracks[self.path]
        # Identical complete files for both feed markers, like the offline smoke fixture.
        self.send_response(200)
        self.send_header('Content-Type', mime)
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)
        served.add(self.path)

    def log_message(self, *args):
        pass


def adb(*args):
    return subprocess.check_output(['adb', *args], timeout=25).decode().strip()


def wait_for(marker, seconds=20):
    until = time.monotonic() + seconds
    while time.monotonic() < until:
        logs = adb('logcat', '-d', '-s', 'flutter:I', 'PiliProbe:I')
        lines = [line for line in logs.splitlines()
                 if any(key in line for key in ('PiliPixelExchange', 'PiliProbe', 'PiliPixelSmoke FAIL'))]
        if any('FAIL' in line for line in lines):
            raise RuntimeError('\n'.join(lines))
        if marker in '\n'.join(lines):
            return lines
        time.sleep(.5)
    raise TimeoutError(f'Missing {marker}, last probe logs {lines}')


def select_receiver():
    # Allow the chooser to finish ranking the non-direct share targets.
    time.sleep(2)
    width, height = map(int, re.findall(r'(\d+)x(\d+)', adb('shell', 'wm', 'size'))[-1])
    path = '/sdcard/pixel-share.xml'
    for attempt in range(8):
        try:
            adb('shell', 'rm', '-f', path)
            adb('shell', 'uiautomator', 'dump', path)
            ui = ElementTree.fromstring(adb('shell', 'cat', path))
            for node in ui.iter('node'):
                if 'PiliProbe' not in (node.get('text'), node.get('content-desc')):
                    continue
                x1, y1, x2, y2 = map(int, re.findall(r'\d+', node.attrib['bounds']))
                if 0 <= x1 < x2 <= width and 0 <= y1 < y2 <= height:
                    adb('shell', 'input', 'tap', str((x1+x2)//2), str((y1+y2)//2))
                    return
        except (subprocess.SubprocessError, ElementTree.ParseError):
            pass
        if attempt in (1, 4):
            x = str(width//2)
            adb('shell', 'input', 'swipe', x, str(height*4//5), x, str(height//4), '450')
        time.sleep(.5)
    raise RuntimeError('PiliProbe was not available on the Android share sheet')


def check():
    adb('shell', 'am', 'force-stop', package)
    adb('logcat', '-c')
    adb('shell', 'am', 'start', '-W', '-n', 'pilipixel.probe/.Receive', '-a', 'pilipixel.probe.RESET')
    wait_for('RESET')
    adb('shell', 'am', 'start', '-W', '-n', f'{package}/com.example.pilinara.MainActivity',
        '-a', 'android.intent.action.VIEW', '-d', 'bilibili://main/pixel-ci/exchange')
    wait_for('PiliPixelExchange waiting for cellular', 40)
    adb('shell', 'cmd', 'connectivity', 'airplane-mode', 'disable')
    adb('shell', 'svc', 'wifi', 'disable')
    adb('emu', 'gsm', 'data', 'home')
    adb('shell', 'svc', 'data', 'enable')
    logs = wait_for('PiliPixelExchange chooser launched', 80)
    for feed in ('home', 'following'):
        assert any(f'cellular PASS {feed} ' in line for line in logs), feed
    assert served == set(tracks), 'Missing tracks ' + str(set(tracks) - served)
    select_receiver()
    print('\n'.join(wait_for('PASS paste + share')))
    print('Verified emulated cellular + host media and separate-UID PNGs. Real carrier test remains separate.')


if __name__ == '__main__':
    with ThreadingHTTPServer(('127.0.0.1', 17420), Fixture) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            check()
        finally:
            server.shutdown()
