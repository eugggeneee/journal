set -euo pipefail
mkdir -p evidence/AVD
pkg=eugggeneee.journal
adb install -r baseline/build/app/outputs/flutter-apk/app-debug.apk
user=$(adb shell am get-current-user | tr -d '\r')
adb shell appwidget grantbind --package "$pkg" --user "$user"
adb shell am start -W -n "$pkg/.Pin"
adb exec-out run-as "$pkg" cat files/pins.txt > evidence/AVD/before.txt
test -s evidence/AVD/before.txt
adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb shell appwidget grantbind --package "$pkg" --user "$user"
adb exec-out run-as "$pkg" cat files/pins.txt > evidence/AVD/after.txt
cmp evidence/AVD/{before,after}.txt
adb shell dumpsys appwidget > evidence/AVD/appwidget.txt
adb shell am start -W -n "$pkg/.Probe"
adb shell getprop ro.product.model > evidence/AVD/device.txt
adb shell getprop ro.build.fingerprint >> evidence/AVD/device.txt
adb shell wm size >> evidence/AVD/device.txt
for i in {1..180}; do
  adb shell run-as "$pkg" test -f files/shots/done.txt && break
  if adb logcat -d -s AndroidRuntime:E | grep -q 'Process: eugggeneee.journal,'; then break; fi
  sleep 1
done
adb exec-out screencap -p > evidence/AVD/emulator.png
adb logcat -d -s AndroidRuntime:E | tail -60
adb exec-out run-as "$pkg" tar cf - -C files/shots . | tar xf - -C evidence/AVD
test -s evidence/AVD/done.txt
adb exec-out run-as "$pkg" cat files/renders.txt > evidence/AVD/renders.txt
