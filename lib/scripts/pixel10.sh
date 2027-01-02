#!/usr/bin/env bash
# From the repository root after patch.ps1 android. Signing is offline.
set -euo pipefail
[[ $# == 0 ]] || { echo "Use pixel10.sh without a channel" >&2; exit 2; }
version=0.8.0
if [[ ${GITHUB_REF:-} == refs/tags/* && $GITHUB_REF != "refs/tags/pixel10-v$version" ]]; then
  echo "Tag must match pixel10-v$version" >&2
  exit 1
fi
if [[ -n ${GITHUB_RUN_NUMBER:-} ]]; then
  [[ $GITHUB_RUN_NUMBER =~ ^[1-9][0-9]{0,7}$ && ${GITHUB_RUN_ATTEMPT:-1} =~ ^[1-9][0-9]?$ ]] || exit 2
  code=$((GITHUB_RUN_NUMBER * 100 + ${GITHUB_RUN_ATTEMPT:-1}))
else
  code=${PILIPIXEL_VERSION_CODE:?Set a new, increasing version code}
fi
[[ $code =~ ^[1-9][0-9]{0,9}$ ]] && ((code > 10701 && code <= 2100000000)) || exit 2
app_id=io.github.treedllycoder.pilipixel10
flutter build apk --release --no-pub --split-per-abi --target-platform android-arm64 \
  --android-project-arg "pixel10=stable" \
  --build-name="$version" --build-number="$code" \
  --dart-define="pili.pixel10=stable" \
  --dart-define="pili.name=$version" --dart-define="pili.code=$code" \
  --dart-define="pili.hash=$(git rev-parse HEAD)" --dart-define="pili.time=$(date +%s)"

apk=build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:?Android SDK not configured}}
tools=$(find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)
out="PiliPixel-$version-$code-arm64-v8a.unsigned"
mkdir -p build/pilipixel
"$tools/zipalign" -f -P 16 4 "$apk" "build/pilipixel/$out"
cd build/pilipixel
"$tools/zipalign" -c -P 16 4 "$out"
python3 - "$out" <<'PYTHON'
import re, sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as apk:
    forbidden = [n for n in apk.namelist() if re.search(r"(libmpv|libmediakit|libav(codec|format|util)|libffmpeg|media_kit|pixel_smoke|pixel_test_network)",n,re.I)]
    if forbidden:
        raise SystemExit(f"Unexpected playback or test payload: {forbidden}")
    if not any(b'PiliPixel/media3' in apk.read(n) for n in apk.namelist() if n.endswith('.dex')):
        raise SystemExit("Missing Media3 bridge")
    print("Media3 bridge and native payload checked")
PYTHON
manifest=$("$tools/aapt" dump xmltree "$out" AndroidManifest.xml)
if grep -Fq 'android:networkSecurityConfig' <<< "$manifest"; then
  echo "Unexpected production network override" >&2
  exit 1
fi
if grep -Fq 'E: profileable' <<< "$manifest"; then
  echo "Benchmark profile leaked into production" >&2
  exit 1
fi
if grep -Fq 'android:supportsPictureInPicture' <<< "$manifest"; then
  echo 'Unexpected picture-in-picture declaration' >&2
  exit 1
fi
badging=$("$tools/aapt" dump badging "$out")
grep -F "package: name='$app_id' versionCode='$code' versionName='$version'" <<< "$badging"
if grep -Fq "android.permission.WRITE_SETTINGS" <<< "$badging"; then
  echo 'Unexpected global settings permission' >&2
  exit 1
fi
grep -Fx "sdkVersion:'37'" <<< "$badging"
grep -Fx "targetSdkVersion:'37'" <<< "$badging"
grep -Fx "application-label:'PiliPixel'" <<< "$badging"
grep -E "^native-code: *'arm64-v8a'[[:space:]]*$" <<< "$badging"
if "$tools/apksigner" verify "$out" &>/dev/null; then
  echo "Unexpected signature on intermediate package" >&2
  exit 1
fi
unzip -p "$out" assets/flutter_assets/assets/images/logo/pilipixel.svg | cmp - ../../assets/images/logo/pilipixel.svg
python3 ../../lib/scripts/check_pixel_elf.py "$out"
python3 - "$out" <<'PYTHON'
import os, sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as apk:
    print("Unsigned APK bytes", os.stat(sys.argv[1]).st_size)
    if any("font_awesome_flutter/" in name for name in apk.namelist()):
        raise SystemExit("Unexpected icon font package")
    dex = [f for f in apk.infolist() if f.filename.endswith('.dex')]
    if not dex or any(f.compress_type != zipfile.ZIP_DEFLATED for f in dex):
        raise SystemExit("Expected compressed Pixel DEX")
    for f in sorted(apk.infolist(), key=lambda f: -f.compress_size)[:10]:
        print(f.filename, f.compress_size, f.file_size)
PYTHON
sha256sum "$out" | tee "$out.sha256"
