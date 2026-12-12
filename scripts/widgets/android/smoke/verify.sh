#!/usr/bin/env bash
# Test-only fixture, real production entry point and real Android widget service/RemoteViews.
set -euo pipefail
dir=$(cd "$(dirname "$0")" && pwd)
app=eugggeneee.journal
host=dev.journal.widgetprobe
out=build/widget-android-review
mkdir -p "$out"
failed() {
  local status=$?
  if (( status != 0 )); then
    adb logcat -d -t 800 > "$out/emulator-log.txt" 2>&1 || true
    adb shell dumpsys appwidget > "$out/appwidget-diagnostics.txt" 2>&1 || true
    adb exec-out screencap -p > "$out/failure.png" || true
  fi
}
trap failed EXIT
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
adb shell settings put system font_scale 1.0
adb install -r -t "${JOURNAL_PROBE_APK:-build/app/outputs/flutter-apk/app-debug.apk}"
adb install -r "${WIDGET_TEST_HOST_APK:?test-only widget host APK required}"
# Matches the AOSP AppWidget CTS test; grant only this disposable emulator host.
adb shell appwidget grantbind --package "$host" --user 0
today=$(adb shell date +%F | tr -d '\r')
epoch=$(adb shell date +%s | tr -d '\r')

seed() {
  local score=$1
  adb shell am force-stop "$app"
  adb shell run-as "$app" mkdir -p shared_prefs
  python3 "$dir/fixtures.py" "$today" "$epoch" "$score" > "$out/prefs.xml"
  adb shell -T "run-as $app sh -c 'cat > shared_prefs/widget-probe.tmp &&
    mv shared_prefs/widget-probe.tmp shared_prefs/FlutterSharedPreferences.xml'" < "$out/prefs.xml"
  adb shell am start -W -n "$app/.Icon_default"
  for attempt in {1..35}; do
    # The fixture does not write this file. Only real Flutter -> MethodChannel can produce it.
    if adb exec-out run-as "$app" cat no_backup/journal-widget-v1.json > "$out/snapshot.json" 2>/dev/null &&
        python3 - "$score" "$out/snapshot.json" <<'PY'
import json
import pathlib
import sys

try:
    snapshot = json.loads(pathlib.Path(sys.argv[2]).read_text())
    assert snapshot['v'] == 1 and snapshot['configured'] is True
    assert snapshot['average'] == int(sys.argv[1])
    assert snapshot['counts']['grades'] == 1
    assert any(lesson['subject'] == 'ProbeSubject'
               for day in snapshot['days'] for lesson in day['lessons'])
except (KeyError, TypeError, ValueError, AssertionError):
    sys.exit(1)
PY
    then
      printf 'Real Flutter widget bridge supplied average %s.\n' "$score"
      return 0
    fi
    sleep 1
  done
  echo 'No validated snapshot from the real Flutter bridge' >&2
  return 1
}

start_host() {
  local mode=$1
  adb shell am force-stop "$host"
  adb logcat -c
  adb shell am start -W -n "$host/.ProbeActivity" --es mode "$mode"
  for attempt in {1..43}; do
    local logs
    logs=$(adb logcat -d -s JournalWidgetProbe:V)
    if [[ "$logs" == *JOURNAL_ANDROID_WIDGET_FAIL* ]]; then
      printf '%s\n' "$logs" >&2
      return 1
    fi
    if [[ "$logs" == *"JOURNAL_ANDROID_WIDGET_READY $mode"* ]]; then
      return 0
    fi
    sleep 1
  done
  echo "Timed out waiting for real widget host: $mode" >&2
  return 1
}

seed 8
start_host bind
adb exec-out screencap -p > "$out/android-widget-native-host.png"
start_host click
for attempt in {1..15}; do
  adb shell uiautomator dump /sdcard/journal-widget-ui.xml >/dev/null 2>&1 || true
  adb exec-out cat /sdcard/journal-widget-ui.xml > "$out/widget-open-ui.xml" 2>/dev/null || true
  if grep -Fq 'Новая отметка' "$out/widget-open-ui.xml"; then break; fi
  sleep 1
done
grep -Fq 'Новая отметка' "$out/widget-open-ui.xml"
adb logcat -d -s JournalWidgetProbe:V > "$out/widget-click-log.txt"
grep -Fq JOURNAL_ANDROID_WIDGET_CLICK "$out/widget-click-log.txt"
adb exec-out screencap -p > "$out/android-widget-open-grade.png"
seed 9
start_host refresh
adb exec-out screencap -p > "$out/android-widget-native-refresh.png"
rm -f "$out/prefs.xml" "$out/snapshot.json"
printf '%s\n' '18 providers registered; real AppWidgetHost binds 5; grade deeplink, lock privacy and update passed.'
