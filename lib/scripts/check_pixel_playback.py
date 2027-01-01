"""Check the Media3 baseline and the inherited network and playback constraints."""
import subprocess

# Pin Git objects so a shallow Actions checkout needs no extra history.
# A directory id covers all descendants, including additions and removals.
frozen = {
    'android/app/build.gradle.kts': 'e4b037ea957ff661c9998dbfe80c434c0aa578ef',
    'android/app/src/main/java/com/example/pilinara/VolumeGuard.java': '40ee3e213620465310c8a570ece52a45d1ba8445',
    'android/app/src/main/kotlin/com/example/pilinara/MainActivity.kt': 'd3fde244950c11cff232d4e592fa1c09ee13c634',
    'android/app/src/main/kotlin/com/example/pilinara/PixelBrightnessManager.kt': '37030bb5d655941c2b603a2d6912846d2a3fc706',
    'android/app/src/main/kotlin/com/example/pilinara/PixelMedia3.kt': 'ac6a3d38a204fd6d230b565a253e6392f21fcc72',
    'android/app/src/main/kotlin/com/example/pilinara/PixelMedia3Renderers.kt': '898b2b59ee875ffed64993701d08d16582ed91c9',
    'android/app/src/main/kotlin/com/example/pilinara/PixelMedia3Source.kt': '1770bd728687896812ca2279fb482f988fbab2cf',
    'android/app/src/main/kotlin/com/example/pilinara/PixelVolumeManager.kt': '7251b590434a4d4987121fb6d2fbf498fd355b35',
    'lib/http': 'fbb23763be7ea188875fa593105707461f6778c9',
    'lib/models/video/play': 'cae7390f6dee0232762c2d9c7ab791d33d11fd5f',
    'lib/models_new/live/live_room_play_info': '81f1d3044065bcc5e45f57cf600e7c110595e371',
    'lib/pages/dynamics': '2a538f99b03632b5ba3ac9f3c83d82602de42572',
    'lib/pages/dynamics_tab': 'dc845e4d04c1f903d4247650d8ac0cf50492202b',
    'lib/pages/home': '53ac49f25f032a8da34e90515c63ac03a07502fa',
    'lib/pages/live_room': '677858eeb38c6844acfb20a85ea32c6e898c754d',
    'lib/pages/rcmd': '5b9c4a6efe3000335696110bbc6afc1c6f00ad61',
    'lib/pages/video': 'aba274e29eaff2242fd4576a7ba9f7654832f292',
    'lib/plugin/pl_player': '05c6776b1e967f8d17a7046b068006850c477329',
    'lib/utils/cdn_node_store.dart': '809b611099b43114e949da25badc726de613fd33',
    'lib/utils/page_utils.dart': 'b52cdd7b6d7ce406e3e5f0cd1c5a3c248c0524af',
    'lib/utils/pixel_brightness.dart': 'a485468980bdbd997a8f6b3232094db4c88cdaf8',
    'lib/utils/pixel_guard.dart': 'ae7149aee6bca9f2260dc2ef11c8ee42245d8964',
    'lib/utils/pixel_media_address.dart': 'f48f559fe05064d955df87af45097fe970e5c911',
    'lib/utils/pixel_playback.dart': '5fdf64f9dc5c184313b5d9fb8a26c2470a153c81',
    'lib/utils/pixel_policy.dart': 'd01ccba1764799aa026482c67692ab26d18eb681',
    'lib/utils/pixel_video.dart': 'b3692cfbe15febba47114f30f7e932f8e148e681',
    'lib/utils/pixel_volume.dart': 'beccdb3e81f1be1526be571ef0bce24256795afe',
    'lib/utils/video_utils.dart': '3c621144f4bd978c6fa363c58d865965164a8e5e',
}

rows = subprocess.check_output(['git', 'ls-tree', 'HEAD', '--', *frozen], text=True)
actual = {path: oid for _, _, oid, path in map(str.split, rows.splitlines())}
changed = [path for path, oid in frozen.items() if actual.get(path) != oid]
if changed:
    raise SystemExit('Playback differs from 0.7.0: ' + ', '.join(changed))
subprocess.run(['git', 'diff', '--exit-code', '--name-only', 'HEAD', '--', *frozen], check=True)
print(f'Playback matches 0.7.0 across {len(frozen)} pinned files and directories')
