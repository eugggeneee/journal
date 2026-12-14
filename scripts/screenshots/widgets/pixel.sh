#!/usr/bin/env bash
set -euo pipefail
pkg=eugggeneee.journal
adb shell wm size | grep -F "Physical size: 1080x2424"
adb shell wm density 420
adb shell wm size
adb shell wm density
adb shell getprop ro.product.model | tee capture/avd.txt
adb shell settings put global sysui_demo_allowed 1
adb shell am broadcast -a com.android.systemui.demo -e command enter
adb shell am broadcast -a com.android.systemui.demo -e command clock -e hhmm 1110
adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb shell appwidget grantbind --package "$pkg" --user 0
for mode in light dark; do
  for page in 0 1 2 3 4; do
    adb logcat -c
    adb shell am start -S -W -n "$pkg/.GalleryActivity" --ei page "$page" --es mode "$mode"
    for i in {1..25}; do
      if adb logcat -d -s JournalCapture:I | grep -q "READY $page"; then break; fi
      sleep 1
    done
    adb logcat -d -s JournalCapture:I AndroidRuntime:E
    adb logcat -d -s JournalCapture:I | grep "READY $page"
    sleep 2
    adb exec-out screencap -p > "capture/pixel-$mode-$page.png"
  done
done
