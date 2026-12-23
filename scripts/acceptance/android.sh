#!/usr/bin/env bash
set -euo pipefail
device="${JOURNAL_PROBE_DEVICE:?missing AVD profile}"
pkg=eugggeneee.journal
uid=$(adb shell am get-current-user | tr -d '\r')
out="evidence/$device"; mkdir -p "$out"
diagnose() {
  local code=$?
  if (( code != 0 ));then
    adb shell dumpsys activity lastanr > "$out/last-anr.txt" 2>&1 || true
    adb logcat -b events -d -s am_anr am_crash > "$out/anr-events.txt" 2>&1 || true
    adb logcat -d -s JournalProbe ActivityManager AndroidRuntime > "$out/probe-log.txt" 2>&1 || true
    adb exec-out screencap -p > "$out/failure-screen.png" 2>/dev/null || true
  fi
}
trap diagnose EXIT
reject_anr() {
  adb logcat -b events -d -s am_anr > "$out/anr-events.txt"
  if grep -F "$pkg" "$out/anr-events.txt" >&2;then
    echo "Journal ANR: refusing both capture and editor validation" >&2;return 1
  fi
}
args=()
if [[ "${JOURNAL_UPGRADE:-false}" == "true" ]]; then
  adb install -r baseline/build/app/outputs/flutter-apk/app-debug.apk
  adb shell appwidget grantbind --package "$pkg" --user "$uid"
  adb shell am start -W -n "$pkg/.PinBeforeV2"
  for ((i=0;i<30;i++));do adb shell run-as "$pkg" test -s files/before-v2.json && break; sleep 1;done
  adb exec-out run-as "$pkg" cat files/before-v2.json > "$out/previous-pins.json";test -s "$out/previous-pins.json"
  args=(--ez upgrade true)
fi
adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb shell appwidget grantbind --package "$pkg" --user "$uid"
adb shell am start -W -n "$pkg/.Probe" --es device "$device" "${args[@]}"
for ((i=0;i<480;i++));do
  if adb shell run-as "$pkg" test -s files/shots-v2/failed.txt;then adb exec-out run-as "$pkg" cat files/shots-v2/failed.txt >&2;exit 1;fi
  adb shell run-as "$pkg" test -s files/shots-v2/done.txt && break
  if adb logcat -d -s AndroidRuntime:E | grep -q "Process: $pkg,";then adb logcat -d -s AndroidRuntime:E | tail -65 >&2;exit 1;fi
  sleep 1
done
adb shell run-as "$pkg" test -s files/shots-v2/done.txt
adb exec-out run-as "$pkg" tar cf - -C files/shots-v2 . | tar xf - -C "$out"
reject_anr
if [[ -s "$out/failed.txt" ]];then cat "$out/failed.txt" >&2;exit 1;fi
adb exec-out screencap -p > "$out/probe-activity.png"
{ adb shell getprop ro.product.model; adb shell getprop ro.build.fingerprint; adb shell wm size; adb shell wm density; } > "$out/device.txt"
adb shell dumpsys appwidget > "$out/appwidget.txt"
if [[ "${JOURNAL_UPGRADE:-false}" == "true" ]];then test -s "$out/upgrade.txt";fi
# Open the installed provider's production configuration Activity via its bound
# AppWidgetManager ID. This is a real emulator screenshot, not a RemoteViews render.
mkdir -p "$out/configure"
count=0
while IFS=$'\t' read -r kind widget_id <&3; do
  case "$kind" in now|schedule|tasks|grades|absences|week|actions) ;; *) exit 1 ;; esac
  [[ "$widget_id" =~ ^[0-9]+$ ]]
  adb shell am start -W -a android.appwidget.action.APPWIDGET_CONFIGURE \
    -n "$pkg/.JournalWidgetConfigureV2" --ei appWidgetId "$widget_id" >/dev/null
  xml="$out/configure/$kind.xml"
  for attempt in 1 2 3; do
    adb shell uiautomator dump /data/local/tmp/journal-v2-editor.xml >/dev/null 2>&1 || true
    adb exec-out cat /data/local/tmp/journal-v2-editor.xml > "$xml" || true
    if python3 scripts/acceptance/configure_check.py "$xml" "$kind";then break;fi
    sleep 1
  done
  reject_anr
  python3 scripts/acceptance/configure_check.py "$xml" "$kind"
  adb exec-out screencap -p > "$out/configure/$kind.png"
  adb shell input keyevent KEYCODE_BACK
  count=$((count+1))
done 3< "$out/configure-ids.tsv"
test "$count" = 7
reject_anr
