set -euo pipefail
export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
sdkmanager --list > "$RUNNER_TEMP/sdk.list"
image=$(awk '$1 ~ /^system-images;android-(35|36|37);(google_apis|default);x86_64$/ {print $1}' "$RUNNER_TEMP/sdk.list" | sort -r | head -n 1)
echo "Testing $image"
test -n "$image"
sdkmanager "$image" 'emulator' 'platform-tools' >/dev/null
export ANDROID_USER_HOME="$HOME/.android"
export ANDROID_AVD_HOME="$ANDROID_USER_HOME/avd"
mkdir -p "$ANDROID_AVD_HOME"
device="$ANDROID_AVD_HOME/Smoke.avd"
echo no | avdmanager create avd --force --name Smoke --package "$image" --path "$device"
if ! test -s "$device/config.ini"; then
  mkdir -p "$device"
  printf 'AvdId=Smoke\nabi.type=x86_64\nhw.cpu.arch=x86_64\nhw.gpu.enabled=yes\nimage.sysdir.1=%s/\n' "$(tr ';' '/' <<< "$image")" > "$device/config.ini"
fi
# Some SDK tool versions write the index in a different user directory.
api=$(cut -d';' -f2 <<< "$image")
printf 'avd.ini.encoding=UTF-8\npath=%s\ntarget=%s\n' "$device" "$api" > "$ANDROID_AVD_HOME/Smoke.ini"
sed -i -E '/^hw.lcd.(width|height|density)[ ]*=/d' "$device/config.ini"
printf '\nhw.lcd.width=1080\nhw.lcd.height=2400\nhw.lcd.density=420\n' >> "$device/config.ini"
emulator -list-avds
df -h "$ANDROID_HOME"
sudo chgrp "$(id -gn)" /dev/kvm
sudo chmod g+rw /dev/kvm
adb start-server
emulator -avd Smoke -no-window -gpu swiftshader -no-snapshot -noaudio -no-boot-anim -memory 2048 > "$RUNNER_TEMP/emulator.log" 2>&1 &
emu=$!
trap 'kill "$emu" 2>/dev/null || true' EXIT
trap 'tail -40 "$RUNNER_TEMP/emulator.log"' ERR
timeout 180 adb wait-for-device
timeout 240 bash -c 'until adb shell getprop sys.boot_completed | grep -q 1; do sleep 2; done'
adb shell getprop ro.build.version.sdk
adb shell input keyevent 82
adb shell settings put global window_animation_scale 0
adb shell settings put global transition_animation_scale 0
adb shell settings put global animator_duration_scale 0
adb shell settings put secure show_ime_with_hard_keyboard 0
trap - ERR
adb shell svc wifi disable
adb shell svc data disable
adb shell cmd connectivity airplane-mode enable || true
pkg=io.github.treedllycoder.pilipixel.nativeapp.test
out="$GITHUB_WORKSPACE/proof"
mkdir -p "$out"
trap 'adb logcat -d -s AndroidRuntime:E PixelNative:I | tail -70; adb exec-out screencap -p > "$out/fail.png"' ERR
adb install app/build/outputs/apk/debug/app-debug.apk
adb shell wm size 1080x2400
adb shell wm density 420
adb shell wm size
adb shell wm density
screen() { adb exec-out screencap -p > "$out/$1.png"; }
waitfor() {
  for i in {1..50}; do
    adb logcat -d -s PixelNative:I > "$out/events.txt"
    if grep -Fq "$1" "$out/events.txt"; then echo "PASS $1"; return; fi
    sleep .45
  done
  return 1
}
check() {
  for i in {1..5}; do
    adb shell uiautomator dump /sdcard/ui.xml >/dev/null || continue
    adb shell cat /sdcard/ui.xml >"$out/$1.xml"
    if grep -Fq "$2" "$out/$1.xml"; then echo "PASS $1"; return; fi
    sleep 1
  done
  return 1
}
tap_node(){
  xy=$(python3 - "$out/$1.xml" "$2" <<'END'
import sys,re,xml.etree.ElementTree as ET
for n in ET.parse(sys.argv[1]).iter('node'):
    if sys.argv[2] in n.get('text','') or sys.argv[2]==n.get('content-desc'):
        l,t,r,b=map(int,re.findall(r"\d+",n.get("bounds")))
        print((l+r)//2,(t+b)//2)
        break
else: raise SystemExit('UI element missing')
END
  )
  test -n "$xy"
  adb shell input tap $xy
}
launch(){
  adb shell am force-stop "$pkg"
  adb logcat -c
  adb shell am start -W -n "$pkg/io.github.treedllycoder.pilipixel.nativeapp.MainActivity"
  sleep 3
}
adb shell cmd uimode night no
launch
screen home
check home "青山与海"
tap_node home "青山与海"
waitfor 'frame part=0'
waitfor 'play=true part=0'
screen watch
waitfor 'frame part=1'
waitfor 'play=true part=1'
adb shell input keyevent 3
waitfor 'paused=true'
adb shell am start -W -n "$pkg/io.github.treedllycoder.pilipixel.nativeapp.MainActivity"
sleep 1
adb shell input keyevent 4
sleep 1
check back '青山与海'
tap_node back "我的"
sleep 1
screen preferences
check preferences '本机历史'
tap_node preferences '本机历史'
check history '青山与海'
adb shell input keyevent 4
sleep 1
adb shell input keyevent 4
sleep 1
check feed '搜索视频'
tap_node feed '搜索视频'
check search '关键词'
screen search
adb shell cmd uimode night yes
adb shell settings put system font_scale 1.45
launch
screen dark
check dark "青山与海"
cat "$out/events.txt"
