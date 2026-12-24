#!/usr/bin/env bash
# Real production SwiftUI rendered on an isolated CI simulator. Not a SpringBoard screenshot.
set -euo pipefail
phase="${1:?phase}";family="${2:?device}"
[[ "$family" == iPhone || "$family" == iPad ]] || exit 2
tmp="${RUNNER_TEMP:?}/journal-apple-$family"
diag="$PWD/diagnostics/$family"; mkdir -p "$tmp" "$diag"
exec > >(tee -a "$diag/$phase.log") 2>&1
echo "UTC $(date -u '+%F %T') phase=$phase family=$family sha=$(git rev-parse HEAD)"
watcher=scripts/acceptance/apple_job.py
limit(){ python3 "$watcher" bounded "$@"; }
case "$phase" in
 prepare)
  sdk="$(limit 45 xcrun --sdk iphonesimulator --show-sdk-path)"
  sdkver="$(limit 45 xcrun --sdk iphonesimulator --show-sdk-version)"
  (( ${sdkver%%.*} >= 27 )) || { echo "Must use a real SDK 27+"; exit 1; }
  printf 'SDK: %s\nDevice: %s\nSHA: %s\n' "$sdkver" "$family" "$(git rev-parse HEAD)" > "$diag/build.txt"
  limit 150 python3 scripts/acceptance/prepare.py apple --out "$tmp"
  limit 225 xcrun swiftc -parse-as-library -sdk "$sdk" -target "$(uname -m)-apple-ios17.0-simulator" \
   -D JOURNAL_WIDGET_PROBE -D JOURNAL_IOS27_SDK "$tmp/Extension.swift" "$tmp/Probe.swift" -o "$tmp/Probe.app/Probe"
  limit 45 codesign --force --sign - "$tmp/Probe.app"
  ;;
 truth)
  limit 150 xcrun --sdk macosx swiftc -O scripts/widgets/WidgetRefreshCore.swift scripts/widgets/WidgetProjection.swift \
   scripts/widgets/ios_v2/{JournalBoard,JournalDaySegments}.swift test/project/widget_schedule_truth_v2.swift -o "$tmp/content-truth"
  TZ=America/Los_Angeles limit 120 "$tmp/content-truth" | tee "$diag/apple-truth.txt"
  limit 150 xcrun --sdk macosx swiftc -O scripts/widgets/WidgetRefreshCore.swift scripts/widgets/WidgetProjection.swift \
   scripts/widgets/ios_v2/{JournalBoard,JournalDaySegments}.swift test/project/widget_russian_copy_v2.swift -o "$tmp/russian-copy"
  TZ=America/Los_Angeles limit 90 "$tmp/russian-copy" test/fixtures/widgets/v2/home.json | tee "$diag/russian-copy.txt"
  ;;
 boot)
  limit 50 xcrun simctl list devices available -j > "$diag/available.json"
  python3 - "$family" "$diag/available.json" "$diag/device.txt" "$diag/build.txt" > "$tmp/udid" <<'PY'
import json,sys
from pathlib import Path
c=[(runtime,d) for runtime,ds in json.load(open(sys.argv[2]))['devices'].items() if '.iOS-27-' in runtime for d in ds
   if d.get('isAvailable') and d['name'].startswith(sys.argv[1])]
if not c:raise SystemExit('Required iOS 27 '+sys.argv[1]+' Simulator is not installed')
runtime,selected=min(c,key=lambda item:item[1]['state']!='Booted')
Path(sys.argv[3]).write_text(Path(sys.argv[4]).read_text()+
  f"Selected simulator: {selected['name']}\nUDID: {selected['udid']}\nRuntime identifier: {runtime}\n")
print(selected['udid'])
PY
  udid=$(cat "$tmp/udid")
  limit 55 xcrun simctl boot "$udid" || { limit 40 xcrun simctl list devices | grep -F "$udid" | grep Booted; }
  limit 420 xcrun simctl bootstatus "$udid" -b
  limit 90 xcrun simctl install "$udid" "$tmp/Probe.app"
  # Both required simulator commands have succeeded. Metadata comes from the
  # already verified SDK selection and real device-list response, not another
  # optional, potentially slow simctl/getenv query in the critical path.
  printf 'Boot status: success\nProbe installation: success\n' >> "$diag/device.txt"
  ;;
 showcase|full)
  udid=$(cat "$tmp/udid")
  [[ "$phase" == showcase ]] && out="$PWD/quick/$family" || out="$PWD/evidence/$family"
  mkdir -p "$out";cp "$diag/device.txt" "$out/"
  if [[ -f "$diag/apple-truth.txt" ]];then cp "$diag/apple-truth.txt" "$diag/russian-copy.txt" "$out/";fi
  limit 30 xcrun simctl terminate "$udid" org.journalqa.widgets.v2 || true
  docs="$(limit 40 xcrun simctl get_app_container "$udid" org.journalqa.widgets.v2 data)/Documents/$phase"
  limit 90 xcrun simctl launch "$udid" org.journalqa.widgets.v2 "--journal-proof=$phase"
  if [[ "$phase" == showcase ]];then
    python3 "$watcher" watch "$docs" "$out" 135 70
    python3 "$watcher" preview "$out" "$(git rev-parse HEAD)"
  else
    python3 "$watcher" watch "$docs" "$out" 600 100
  fi
  ;;
 diagnose)
  if [[ -s "$tmp/udid" ]];then
    udid=$(cat "$tmp/udid")
    limit 25 xcrun simctl list devices > "$diag/devices-at-end.txt" || true
    limit 25 xcrun simctl spawn "$udid" log show --last 2m --predicate 'process == "Probe"' --style compact > "$diag/probe-runtime.log" || true
    limit 45 xcrun simctl shutdown "$udid" || true
  fi
  ;;
 *) exit 2 ;;
esac
