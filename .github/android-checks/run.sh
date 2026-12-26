#!/bin/bash
# Starts an emulator, installs the app and drives it: run.sh <api level> <group>...
set -uo pipefail
api="$1"; shift
here="$(cd "$(dirname "$0")" && pwd)"
tools="$ANDROID_HOME/cmdline-tools/latest/bin"
image="system-images;android-$api;google_apis;x86_64"
echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm.rules > /dev/null
sudo udevadm control --reload-rules && sudo udevadm trigger --name-match=kvm
# `yes` ends with a broken pipe: only the manager's own status counts. An archive may arrive damaged.
for try in 1 2 3; do
  yes 2> /dev/null | "$tools/sdkmanager" --install platform-tools emulator "$image" > sdk.log 2>&1
  [ "${PIPESTATUS[1]}" = 0 ] && break
  tail -5 sdk.log
  [ $try = 3 ] && exit 1
  sleep 20
done
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
# The manager and the emulator look for devices in different folders on these runners.
export ANDROID_AVD_HOME="$HOME/.android/avd"; mkdir -p "$ANDROID_AVD_HOME"
echo no | "$tools/avdmanager" create avd -n checks -k "$image" -d pixel_6 --force > avd.log 2>&1 || { cat avd.log; exit 1; }
emulator -avd checks -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect -memory 4096 -cores 4 \
  -camera-back emulated -camera-front none > emulator.log 2>&1 &
emulator=$!
until [ "$(adb shell getprop sys.boot_completed 2> /dev/null | tr -d '\r')" = 1 ]; do
  kill -0 $emulator 2> /dev/null && [ $SECONDS -lt 420 ] || { tail -40 emulator.log; exit 1; }
  sleep 2
done
echo "started after $SECONDS s"
for setting in window_animation_scale transition_animation_scale animator_duration_scale; do adb shell settings put global $setting 0; done
adb shell settings put global hide_error_dialogs 1
adb shell settings put secure show_ime_with_hard_keyboard 1
adb shell svc power stayon true
adb shell wm dismiss-keyguard
echo "emulator: API $(adb shell getprop ro.build.version.sdk), $(adb shell wm size), $(adb shell wm density), page size $(adb shell getconf PAGE_SIZE)"
adb install -r apk/*.apk > install.log 2>&1 || { cat install.log; exit 1; }
# Permissions are asked again, as on a phone.
python3 "$here/checks.py" "$@"
status=$?
adb logcat -d -s AndroidRuntime:E EvalStore:V Eval:V SwiftRuntime:V > app.log 2>&1
grep -v -- "--------- beginning" app.log | tail -40
sudo apt-get install -y -q webp > /dev/null 2>&1
for f in shots/*.png; do cwebp -quiet -q 75 "$f" -o "${f%.png}.webp" && rm "$f"; done
ls shots | wc -l
adb emu kill > /dev/null 2>&1
exit $status
