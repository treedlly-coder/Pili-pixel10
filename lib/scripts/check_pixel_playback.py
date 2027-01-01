"""Check the Media3 baseline and the inherited network and playback constraints."""
import subprocess

# Pin Git objects so a shallow Actions checkout needs no extra history.
# A directory id covers all descendants, including additions and removals.
frozen = {
    'android/app/build.gradle.kts': 'e4b037ea957ff661c9998dbfe80c434c0aa578ef',
    'android/app/src/main/java/com/example/pilinara/VolumeGuard.java': '40ee3e213620465310c8a570ece52a45d1ba8445',
    'android/app/src/main/kotlin/com/example/pilinara/MainActivity.kt': 'a4a982565c1ec555db044af5a4a9fece90de85c1',
    'android/app/src/main/kotlin/com/example/pilinara/PixelBrightnessManager.kt': '37030bb5d655941c2b603a2d6912846d2a3fc706',
    'android/app/src/main/kotlin/com/example/pilinara/PixelMedia3.kt': 'e851a0b7c83247e1ae290e04a9beb75cbea661e9',
    'android/app/src/main/kotlin/com/example/pilinara/PixelMedia3Renderers.kt': 'ef2e2311ebd3909d4eb2c69bb6fda9ede6331687',
    'android/app/src/main/kotlin/com/example/pilinara/PixelMedia3Source.kt': '3b6263bccf3003047fe0358d937c098fce426561',
    'android/app/src/main/kotlin/com/example/pilinara/PixelVolumeManager.kt': '7251b590434a4d4987121fb6d2fbf498fd355b35',
    'lib/http': '7d44fe128bb9d7389e137081aa03c1b094d6a96d',
    'lib/models/video/play': 'cae7390f6dee0232762c2d9c7ab791d33d11fd5f',
    'lib/models_new/live/live_room_play_info': '81f1d3044065bcc5e45f57cf600e7c110595e371',
    'lib/pages/dynamics': '2a538f99b03632b5ba3ac9f3c83d82602de42572',
    'lib/pages/dynamics_tab': 'dc845e4d04c1f903d4247650d8ac0cf50492202b',
    'lib/pages/home': '53ac49f25f032a8da34e90515c63ac03a07502fa',
    'lib/pages/live_room': '677858eeb38c6844acfb20a85ea32c6e898c754d',
    'lib/pages/rcmd': '5b9c4a6efe3000335696110bbc6afc1c6f00ad61',
    'lib/pages/video': '9e1d2525b93479539944023a2e3bd45c8500beaf',
    'lib/plugin/pl_player': 'b0be04deded7a10098ab37ff4f7d377e8a8fa247',
    'lib/utils/cdn_node_store.dart': '809b611099b43114e949da25badc726de613fd33',
    'lib/utils/page_utils.dart': 'b52cdd7b6d7ce406e3e5f0cd1c5a3c248c0524af',
    'lib/utils/pixel_brightness.dart': 'a485468980bdbd997a8f6b3232094db4c88cdaf8',
    'lib/utils/pixel_guard.dart': 'ae7149aee6bca9f2260dc2ef11c8ee42245d8964',
    'lib/utils/pixel_media_address.dart': 'f48f559fe05064d955df87af45097fe970e5c911',
    'lib/utils/pixel_playback.dart': '6eba95bb0a35689868c37591b9942fcd77c4c5aa',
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
