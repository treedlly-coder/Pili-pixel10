#!/usr/bin/env bash
# Invoke once on the existing disposable AVD after the five offline trials.
set -euo pipefail
[[ "$(adb emu avd name | tr -d '\r' | sed -n '1p')" == Smoke ]] || {
  echo 'Refusing to run exchange checks outside the disposable emulator.' >&2
  exit 1
}
tools=$(find "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)
platform=$(find "$ANDROID_HOME/platforms" -name android.jar | sort -V | tail -1)
out=$(mktemp -d "$RUNNER_TEMP/exchange.XXXXXXXX")
src=test/pixel_probe
mkdir "$out/dex"
javac --release 17 -classpath "$platform" -d "$out" "$src/Receive.java"
"$tools/d8" --min-api 35 --lib "$platform" --output "$out/dex" "$out/pilipixel/probe/Receive.class"
"$tools/aapt2" link -I "$platform" --manifest "$src/AndroidManifest.xml" -o "$out/base.apk"
zip -q -j -0 "$out/base.apk" "$out/dex/classes.dex"
"$tools/zipalign" -f 4 "$out/base.apk" "$out/aligned.apk"
# No application signing key, shared UID, media permission or uploaded probe APK.
"$tools/apksigner" sign --ks "$RUNNER_TEMP/test.p12" --ks-pass pass:android \
  --out "$out/probe.apk" "$out/aligned.apk"
adb install -t "$out/probe.apk"
sdk=$(adb shell getprop ro.build.version.sdk | tr -d '\r')
cleanup() {
  adb shell am force-stop io.github.treedllycoder.pilipixel10
  if (( sdk >= 37 )); then
    adb shell pm revoke io.github.treedllycoder.pilipixel10 android.permission.ACCESS_LOCAL_NETWORK
  fi
  adb shell svc data disable
  adb shell cmd connectivity airplane-mode enable
  adb uninstall pilipixel.probe
}
trap cleanup EXIT
if (( sdk >= 37 )); then
  # Access only for the test process's AVD-to-host connection. Already declared for DLNA.
  adb shell pm grant io.github.treedllycoder.pilipixel10 android.permission.ACCESS_LOCAL_NETWORK
fi
python3 "$src/exchange.py"
