#!/usr/bin/env bash
# Run from repository root after applying patch.ps1 android. Never touches
# the production application or the production signing key.
set -euo pipefail
app=io.github.treedllycoder.pilipixel10.bench
runner=pilipixel.bench/androidx.test.runner.AndroidJUnitRunner
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:?Android SDK required}}
tools=$(find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)
out=build/pixel-experiment
mkdir -p "$out"
mode=${1:-cold}
case "$mode" in
  build|assemble)
    flutter build apk --release --no-pub --split-per-abi --target-platform android-arm64 \
      --android-project-arg pixel10=stable --android-project-arg pixelProfile=true \
      --dart-define=pili.pixel10=stable --dart-define=pili.benchmark=true \
      --dart-define=pili.name=0.29.10 --dart-define=pili.code=1 --build-name=0.29.10 --build-number=1
    if [[ "$mode" == build ]]; then
      (cd android && ./gradlew :pixelbenchmark:assembleDebug -PpixelBench=true -PpixelProfile=true -Ppixel10=stable)
    fi
    apk=build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
    "$tools/aapt" dump badging "$apk" > "$out/manifest.txt"
    grep -Fq "package: name='$app'" "$out/manifest.txt"
    "$tools/aapt" dump xmltree "$apk" AndroidManifest.xml > "$out/tree.txt"
    grep -q 'E: profileable' "$out/tree.txt"
    "$tools/zipalign" -f -P 16 4 "$apk" "$out/aligned.apk"
    if [[ "$mode" == assemble ]]; then
      test -f build/pixelbenchmark/outputs/apk/debug/pixelbenchmark-debug.apk
      "$tools/aapt" dump badging build/pixelbenchmark/outputs/apk/debug/pixelbenchmark-debug.apk > "$out/runner.txt"
      grep -Fq "package: name='pilipixel.bench'" "$out/runner.txt"
      echo "Profile target and isolated test APK verified"
      exit 0
    fi
    key=${HOME}/.android/pilipixel-benchmark-only.jks
    if [[ ! -f "$key" ]]; then
      mkdir -p "${HOME}/.android"
      (umask 077; keytool -genkeypair -alias experiment -keystore "$key" -storepass android \
        -keypass android -dname "CN=PiliPixel local benchmark" -keyalg RSA -validity 3650)
    fi
    "$tools/apksigner" sign --ks "$key" --ks-pass pass:android --out "$out/bench.apk" "$out/aligned.apk"
    adb install -r "$out/bench.apk"
    adb install -r build/pixelbenchmark/outputs/apk/debug/pixelbenchmark-debug.apk
    ;;
  cold|feed|watchAndReturn|energy)
    file="$out/$mode-$(date +%Y%m%d-%H%M%S)"
    adb shell am instrument -w -e class "pilipixel.bench.PixelJourney#$mode" \
      -e runs "${RUNS:-5}" "$runner" | tee "$file.txt"
    grep -q 'OK (1 test)' "$file.txt"
    adb shell dumpsys meminfo "$app" > "$file-memory.txt"
    ;;
  *) echo 'Choose build, cold, feed, watchAndReturn or energy' >&2; exit 2 ;;
esac
