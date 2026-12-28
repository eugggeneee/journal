#!/usr/bin/env bash
set -euo pipefail
device="${JOURNAL_PROBE_DEVICE:?missing AVD profile}"
pkg=eugggeneee.journal
uid=$(adb shell am get-current-user | tr -d '\r')
out="evidence/$device"; mkdir -p "$out"
diagnose() {
  local code=${1:-$?}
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
  for ((i=0;i<45;i++));do
    if adb shell run-as "$pkg" test -s files/baseline-failed.txt;then
      adb exec-out run-as "$pkg" cat files/baseline-failed.txt > "$out/baseline-failed.txt"
      cat "$out/baseline-failed.txt" >&2;exit 1
    fi
    adb shell run-as "$pkg" test -s files/before-v2.json && break
    sleep 1
  done
  adb shell run-as "$pkg" test -s files/before-v2.json
  adb exec-out run-as "$pkg" cat files/before-v2.json > "$out/previous-pins.json"
  python3 scripts/acceptance/configure_check.py baseline "$out/previous-pins.json"
  args=(--ez upgrade true)
fi
adb install -r build/app/outputs/flutter-apk/app-debug.apk
# The disposable emulator may post only the opt-in synthetic tracking test,
# never a real student's notification. No production permission grant occurs.
adb shell pm grant "$pkg" android.permission.POST_NOTIFICATIONS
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
pref_snapshot(){
  adb exec-out run-as "$pkg" cat shared_prefs/journal.widgets.v2.xml | python3 -c 'import sys,xml.etree.ElementTree as ET;root=ET.parse(sys.stdin).getroot();out=ET.Element("map");out.extend(n for n in root if n.tag=="string" and (n.get("name") or "").startswith("instance:"));print(ET.tostring(out,encoding="unicode"))' > "$1"
  test -s "$1"
}
pref_snapshot "$out/editor-instances-before.xml"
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
  # Tap the actual native cancel control identified from its semantic bounds.
  read -r cancel_x cancel_y < <(python3 scripts/acceptance/configure_check.py "$xml" "$kind" cancel)
  adb shell input tap "$cancel_x" "$cancel_y"
  count=$((count+1))
done 3< "$out/configure-ids.tsv"
test "$count" = 7
reject_anr
# Exercise a real per-instance change through the same bound Activity.
# All earlier screenshots represent the untouched initial draft.
pref_snapshot "$out/editor-instances-after-cancel.xml"
python3 scripts/acceptance/configure_check.py instances "$out/editor-instances-before.xml" "$out/editor-instances-after-cancel.xml"
tasks_id=$(awk -F '\t' '$1=="tasks"{print $2}' "$out/configure-ids.tsv")
[[ "$tasks_id" =~ ^[0-9]+$ ]]
open_tasks_editor(){
  adb shell am start -W -a android.appwidget.action.APPWIDGET_CONFIGURE \
    -n "$pkg/.JournalWidgetConfigureV2" --ei appWidgetId "$tasks_id" >/dev/null
}
fresh_tasks_dump(){
  for attempt in 1 2 3;do
    adb shell uiautomator dump /data/local/tmp/journal-v2-editor-check.xml >/dev/null 2>&1 || true
    adb exec-out cat /data/local/tmp/journal-v2-editor-check.xml > "$out/editor-draft.xml" || true
    if python3 scripts/acceptance/configure_check.py "$out/editor-draft.xml" tasks;then return 0;fi
    sleep 1
  done
  return 1
}
select_light(){
  fresh_tasks_dump
  read -r light_x light_y < <(python3 scripts/acceptance/configure_check.py "$out/editor-draft.xml" tasks Светлая)
  adb shell input tap "$light_x" "$light_y"
  fresh_tasks_dump
  grep -F 'Цвет · Светлая' "$out/editor-draft.xml"
}
# Exercise the real Spinner, not just its underlying preferences or native
# provider API. Every coordinate comes from observed accessibility-node bounds.
# The editor and dropdown may each need scrolling on a smaller AVD.
dump_motif_ui(){
  local target=$1
  adb shell rm -f /data/local/tmp/journal-v2-motif.xml
  if ! adb shell uiautomator dump /data/local/tmp/journal-v2-motif.xml >/dev/null 2>&1;then return 1;fi
  adb exec-out cat /data/local/tmp/journal-v2-motif.xml > "$target"
  test -s "$target"
}
select_motif(){
  local tag=$1 label=$2 point move reach=false choose=false
  local control="$out/editor-motif-$tag-control.xml"
  local choice="$out/editor-motif-$tag-choice.xml"
  local selected="$out/editor-motif-$tag-selected.xml"
  for attempt in $(seq 1 12);do
    if ! dump_motif_ui "$control";then sleep 1;continue;fi
    if point=$(python3 scripts/acceptance/configure_check.py motif-control "$control" 2>/dev/null);then
      read -r px py <<< "$point"
      adb shell input tap "$px" "$py"
      reach=true;break
    fi
    if move=$(python3 scripts/acceptance/configure_check.py editor-scroll "$control" 2>/dev/null);then
      read -r x1 y1 x2 y2 <<< "$move"
      adb shell input swipe "$x1" "$y1" "$x2" "$y2" 450
    else sleep 1;fi
  done
  test "$reach" = true
  for attempt in $(seq 1 12);do
    if ! dump_motif_ui "$choice";then sleep 1;continue;fi
    if point=$(python3 scripts/acceptance/configure_check.py motif-choice "$choice" "$label" 2>/dev/null);then
      read -r px py <<< "$point"
      adb shell input tap "$px" "$py"
      choose=true;break
    fi
    if move=$(python3 scripts/acceptance/configure_check.py editor-scroll "$choice" popup 2>/dev/null);then
      read -r x1 y1 x2 y2 <<< "$move"
      adb shell input swipe "$x1" "$y1" "$x2" "$y2" 450
    else sleep 1;fi
  done
  test "$choose" = true
  for attempt in $(seq 1 6);do
    if dump_motif_ui "$selected" && python3 scripts/acceptance/configure_check.py motif-selected "$selected" "$label";then
      adb exec-out screencap -p > "$out/editor-motif-$tag.png"
      return 0
    fi
    sleep 1
  done
  return 1
}
open_tasks_editor
select_motif cancel 'Сплошной фон'
read -r cancel_x cancel_y < <(python3 scripts/acceptance/configure_check.py editor-fixed "$out/editor-motif-cancel-selected.xml" Отмена)
adb shell input tap "$cancel_x" "$cancel_y"
pref_snapshot "$out/editor-instances-after-motif-cancel.xml"
python3 scripts/acceptance/configure_check.py instances "$out/editor-instances-before.xml" "$out/editor-instances-after-motif-cancel.xml"
open_tasks_editor
select_light
select_motif back '02 · Орбита'
adb shell input keyevent KEYCODE_BACK
pref_snapshot "$out/editor-instances-after-back.xml"
python3 scripts/acceptance/configure_check.py instances "$out/editor-instances-before.xml" "$out/editor-instances-after-back.xml"
open_tasks_editor
select_light
select_motif save '02 · Орбита'
read -r save_x save_y < <(python3 scripts/acceptance/configure_check.py editor-fixed "$out/editor-motif-save-selected.xml" Сохранить)
# The provider commits preferences before dispatching RemoteViews. Do not
# accept that transient value: a failed dispatch restores the old preference
# and leaves the Configure Activity open. Observe the actual Activity finish
# first, then read the durable preference from disk.
timeout 5s adb shell dumpsys activity activities > "$out/editor-save-before-activity.txt"
python3 scripts/acceptance/configure_check.py editor-activity "$out/editor-save-before-activity.txt" opened
adb shell input tap "$save_x" "$save_y"
closed=false
deadline=$((SECONDS+25))
while (( SECONDS < deadline ));do
  if timeout 4s adb shell dumpsys activity activities > "$out/editor-save-after-activity.txt" &&
     python3 scripts/acceptance/configure_check.py editor-activity "$out/editor-save-after-activity.txt" closed 2>/dev/null;then
    closed=true;break
  fi
  sleep 1
done
test "$closed" = true
python3 scripts/acceptance/configure_check.py editor-activity "$out/editor-save-after-activity.txt" closed
# A crash must not be interpreted as a successful editor finish.
adb logcat -b events -d -s am_crash > "$out/editor-save-crash-events.txt"
if grep -F "$pkg" "$out/editor-save-crash-events.txt";then exit 1;fi
pref_snapshot "$out/editor-instances-after-save.xml"
python3 scripts/acceptance/configure_check.py instances "$out/editor-instances-before.xml" "$out/editor-instances-after-save.xml" "$tasks_id" 02
reject_anr
# The most demanding real editor at 200% in dark mode. The AVD is isolated
# test infrastructure; restore its settings even if the check fails.
old_font=$(adb shell settings get system font_scale | tr -d '\r')
old_night=$(adb shell cmd uimode night | tr -d '\r')
restore_editor_mode(){
  if [[ "$old_font" == null || -z "$old_font" ]];then adb shell settings delete system font_scale >/dev/null || true
  else adb shell settings put system font_scale "$old_font" >/dev/null || true;fi
  case "$old_night" in
    *yes) adb shell cmd uimode night yes >/dev/null || true;;
    *no) adb shell cmd uimode night no >/dev/null || true;;
    *) adb shell cmd uimode night auto >/dev/null || true;;
  esac
}
trap 'status=$?; restore_editor_mode; diagnose "$status"' EXIT
adb shell settings put system font_scale 2.0
adb shell cmd uimode night yes >/dev/null
now_id=$(awk -F '\t' '$1=="now"{print $2}' "$out/configure-ids.tsv")
[[ "$now_id" =~ ^[0-9]+$ ]]
adb shell am start -W -a android.appwidget.action.APPWIDGET_CONFIGURE -n "$pkg/.JournalWidgetConfigureV2" --ei appWidgetId "$now_id" >/dev/null
xml="$out/editor-maximum-dark.xml"
for attempt in 1 2 3;do
  adb shell uiautomator dump /data/local/tmp/journal-v2-editor-max.xml >/dev/null 2>&1 || true
  adb exec-out cat /data/local/tmp/journal-v2-editor-max.xml > "$xml" || true
  if python3 scripts/acceptance/configure_check.py "$xml" now;then break;fi
  sleep 1
done
python3 scripts/acceptance/configure_check.py "$xml" now
adb exec-out screencap -p > "$out/editor-maximum-dark.png"
adb shell input keyevent KEYCODE_BACK
restore_editor_mode
trap diagnose EXIT
reject_anr
printf '%s\n' '7 visible Cancel actions, real palette draft + native system Back, and explicit Save preserve all other widget instances. Native maximum-size dark editor passed fixed-control bounds.' > "$out/editor-interactions.txt"
