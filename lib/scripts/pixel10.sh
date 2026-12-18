#!/usr/bin/env bash
# Run from the repo root after patch.ps1 android. Only build the Pixel 10 ABI.
set -euo pipefail
channel=${1:-preview}
version=0.11.0
code=${GITHUB_RUN_NUMBER:-$(git rev-list --count HEAD)}
[[ $code =~ ^[1-9][0-9]*$ ]] || exit 2
app_id=io.github.treedllycoder.pilipixel10
prefix=Pili-pixel10
case "$channel" in
  preview)
    app_id+=.preview
    prefix+=-0.11-preview
    version+=-preview
    ;;
  stable)
    [[ -f android/key.properties ]] || { echo "Missing android/key.properties" >&2; exit 1; }
    if [[ -n ${GITHUB_REF:-} && $GITHUB_REF != "refs/tags/pixel10-v$version" ]]; then
      echo "Tag must match pixel10-v$version" >&2
      exit 1
    fi
    ;;
  *) echo "Expected preview or stable" >&2; exit 2 ;;
esac

flutter build apk --release --no-pub --split-per-abi --target-platform android-arm64 \
  --android-project-arg "pixel10=$channel" \
  --build-name="$version" --build-number="$code" \
  --dart-define="pili.pixel10=$channel" \
  --dart-define="pili.name=$version" --dart-define="pili.code=$code" \
  --dart-define="pili.hash=$(git rev-parse HEAD)" --dart-define="pili.time=$(date +%s)"

apk=build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:?Android SDK not configured}}
tools=$(find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)
"$tools/apksigner" verify --print-certs "$apk"
badging=$("$tools/aapt" dump badging "$apk")
grep -F "package: name='$app_id' versionCode='$code' versionName='$version'" <<< "$badging"
grep -E "^native-code: *'arm64-v8a'[[:space:]]*$" <<< "$badging"
out="$prefix-$code-arm64-v8a.apk"
mkdir -p build/pixel10
cp "$apk" "build/pixel10/$out"
cd build/pixel10
sha256sum "$out" > "$out.sha256"
sha256sum --check "$out.sha256"
