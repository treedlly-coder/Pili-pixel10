"""Keep the 0.30.0 display migration isolated from 0.29.10 (8601) playback."""
import subprocess

# git ls-tree 093557d5dc2f5f0e06f6761664b907414607eb27 -- <paths>
# Pin Git objects so a shallow Actions checkout needs no extra history.
# A directory id covers all descendants, including additions and removals.
frozen = {
    'android/app/src/main/java/com/example/pilinara/VolumeGuard.java': '40ee3e213620465310c8a570ece52a45d1ba8445',
    'android/app/src/main/kotlin/com/example/pilinara/PixelBrightnessManager.kt': '37030bb5d655941c2b603a2d6912846d2a3fc706',
    'android/app/src/main/kotlin/com/example/pilinara/PixelVolumeManager.kt': '7251b590434a4d4987121fb6d2fbf498fd355b35',
    'lib/http': '793c3f8eca65ddfcd3e38813c5e75f279e94414f',
    'lib/models/video/play': 'dd2c8274adec9d0950747eaf3ed8ff6436520b66',
    'lib/pages/dynamics': '2a538f99b03632b5ba3ac9f3c83d82602de42572',
    'lib/pages/dynamics_tab': '4de0a3650ea9829a2049651f6c4d8112d6db8345',
    'lib/pages/home': 'c9620dcc75806f609e8458cef53ed6619d6b48e3',
    'lib/pages/live_room': '677858eeb38c6844acfb20a85ea32c6e898c754d',
    'lib/pages/rcmd': '39d9ac0c76379f93aa666660dff15c04182800b4',
    'lib/pages/video': 'f82b75c6e23bd691fe947c51e289566eb56d8f1b',
    'lib/plugin/pl_player': '2dac184807058dd567cf37f5305907014a8daa2f',
    'lib/scripts/pixel_media.py': '2fdf3b2ed3812fadd78ddd80548ef533752b0605',
    'lib/utils/cdn_node_store.dart': '809b611099b43114e949da25badc726de613fd33',
    'lib/utils/page_utils.dart': 'b52cdd7b6d7ce406e3e5f0cd1c5a3c248c0524af',
    'lib/utils/pixel_brightness.dart': 'a485468980bdbd997a8f6b3232094db4c88cdaf8',
    'lib/utils/pixel_guard.dart': 'ae7149aee6bca9f2260dc2ef11c8ee42245d8964',
    'lib/utils/pixel_media_address.dart': 'f48f559fe05064d955df87af45097fe970e5c911',
    'lib/utils/pixel_playback.dart': '8ee6f5b9784f98a3f49b912dc3c1ca5dab988983',
    'lib/utils/pixel_policy.dart': '582d194eb39e124993bbce1fc26199e7c4278cf0',
    'lib/utils/pixel_video.dart': 'b3692cfbe15febba47114f30f7e932f8e148e681',
    'lib/utils/pixel_volume.dart': '75deec58dbf1b22de8c078c837c8ab08a511dc12',
    'lib/utils/video_utils.dart': '3c621144f4bd978c6fa363c58d865965164a8e5e',
    'packages/pixel_volume': '66e879e1312dda7489ae9b9a194d21330bc5b1f9',
}

rows = subprocess.check_output(['git', 'ls-tree', 'HEAD', '--', *frozen], text=True)
actual = {path: oid for _, _, oid, path in map(str.split, rows.splitlines())}
changed = [path for path, oid in frozen.items() if actual.get(path) != oid]
if changed:
    raise SystemExit('Playback differs from 8601: ' + ', '.join(changed))
subprocess.run(['git', 'diff', '--exit-code', '--name-only', 'HEAD', '--', *frozen], check=True)
print(f'Playback matches 8601 across {len(frozen)} pinned files and directories')
