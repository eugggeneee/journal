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
ipad_session() {
  [[ "$family" == iPad && "${JOURNAL_IPAD_SESSION:-}" == 1 &&
     "${RUNNER_ENVIRONMENT:-}" == github-hosted && "${GITHUB_ACTIONS:-}" == true ]]
}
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
  limit 300 xcrun --sdk macosx swiftc -O scripts/widgets/WidgetRefreshCore.swift scripts/widgets/WidgetProjection.swift \
   scripts/widgets/ios_v2/{JournalBoard,JournalDaySegments,JournalTimelineMoments}.swift test/project/widget_schedule_truth_v2.swift -o "$tmp/content-truth"
  TZ=America/Los_Angeles limit 120 "$tmp/content-truth" | tee "$diag/apple-truth.txt"
  limit 240 xcrun --sdk macosx swiftc -O scripts/widgets/WidgetRefreshCore.swift scripts/widgets/WidgetProjection.swift \
   scripts/widgets/ios_v2/{JournalBoard,JournalDaySegments}.swift test/project/widget_russian_copy_v2.swift -o "$tmp/russian-copy"
  TZ=America/Los_Angeles limit 90 "$tmp/russian-copy" test/fixtures/widgets/v2/home.json | tee "$diag/russian-copy.txt"
  limit 90 xcrun --sdk macosx swiftc -Onone scripts/widgets/WidgetProjection.swift \
   test/project/widget_activity_freshness.swift -o "$tmp/activity-boundary"
  limit 45 "$tmp/activity-boundary" | tee "$diag/activity-boundary.txt"
  # Keep assertions active: this isolated Foundation oracle exercises the
  # actual shared generation store and recovery, not an instrumented mock.
  limit 240 xcrun --sdk macosx swiftc -Onone scripts/widgets/{WidgetStore,WidgetRefreshCore,WidgetProjection,WidgetRefreshStore}.swift \
   scripts/widgets/ios_v2/{JournalBoard,JournalDaySegments,JournalNativeRefresh}.swift \
   test/project/widget_sync_native_v2.swift -o "$tmp/native-refresh"
  limit 90 "$tmp/native-refresh" test/fixtures/widgets/v2 | tee "$diag/native-refresh.txt"
  ;;
 boot)
  limit 50 xcrun simctl list devices available -j > "$diag/available.json"
  python3 - "$family" "$diag/available.json" "$diag/device.txt" "$diag/build.txt" > "$tmp/udid" <<'PY'
import json,sys
from pathlib import Path
c=[(runtime,d) for runtime,ds in json.load(open(sys.argv[2]))['devices'].items() if '.iOS-27-' in runtime for d in ds
   if d.get('isAvailable') and d['name'].startswith(sys.argv[1])]
if not c:raise SystemExit('Required iOS 27 '+sys.argv[1]+' Simulator is not installed')
# Prefer the same form factors as the app gallery while still requiring SDK 27.
preferred={'iPad':'iPad (A16)','iPhone':'iPhone 17'}[sys.argv[1]]
runtime,selected=min(c,key=lambda item:(item[1]['name']!=preferred,item[1]['state']!='Booted'))
Path(sys.argv[3]).write_text(Path(sys.argv[4]).read_text()+
  f"Selected simulator: {selected['name']}\nUDID: {selected['udid']}\nRuntime identifier: {runtime}\n")
print(selected['udid'])
PY
  udid=$(cat "$tmp/udid")
  limit 55 xcrun simctl boot "$udid" || { limit 40 xcrun simctl list devices | grep -F "$udid" | grep Booted; }
  # A visible Simulator may help the disposable runner, but Xcode 27's
  # hosted service can expose simctl without a launchable Simulator.app.
  # This is optional preparation, not the native proof: bootstatus, install,
  # launch and all image/meaning gates below remain mandatory.
  if [[ "${JOURNAL_WIDGET_SIMULATOR_UI:-}" == 1 && "${RUNNER_ENVIRONMENT:-}" == github-hosted && "${GITHUB_ACTIONS:-}" == true ]]; then
    if ! developer="$(limit 10 xcode-select -p)" || [[ "$developer" != /* || ! -d "$developer/Applications/Simulator.app" ]]; then
      printf 'Simulator UI unavailable: selected developer app not found; continuing mandatory simctl checks.\n' | tee -a "$diag/device.txt"
    elif limit 30 open -a "$developer/Applications/Simulator.app" --args -CurrentDeviceUDID "$udid"; then
      printf 'Simulator UI requested for %s\n' "$udid" >> "$diag/device.txt"
    else
      printf 'Simulator UI unavailable: selected app could not open; continuing mandatory simctl checks.\n' | tee -a "$diag/device.txt"
    fi
  fi
  limit 420 xcrun simctl bootstatus "$udid" -b
  # The iPad worker reached booted but its install exceeded 90s. Keep a
  # bounded 180s deadline; no successful install or native proof is waived.
  limit 180 xcrun simctl install "$udid" "$tmp/Probe.app"
  # Both required simulator commands have succeeded. Metadata comes from the
  # already verified SDK selection and real device-list response, not another
  # optional, potentially slow simctl/getenv query in the critical path.
  printf 'Boot status: success\nProbe installation: success\n' >> "$diag/device.txt"
  ;;
 showcase|full)
  [[ "$phase" == showcase ]] && out="$PWD/quick/$family" || out="$PWD/evidence/$family"
  mkdir -p "$out";cp "$diag/device.txt" "$out/"
  if [[ -f "$diag/apple-truth.txt" ]];then cp "$diag/apple-truth.txt" "$diag/russian-copy.txt" "$diag/native-refresh.txt" "$diag/activity-boundary.txt" "$out/";fi
  if [[ "$phase" == showcase ]];then
    # One native process writes the showcase first, then the complete matrix.
    # Do not terminate/relaunch it: the second simctl launch timed out on CI
    # despite a successful first launch and the already installed app.
    udid=$(cat "$tmp/udid")
    if ipad_session; then
      # The iPad service stalled on get_app_container after a successful
      # installation. Bind to the PID of the one combined launch instead.
      export SIMCTL_CHILD_JOURNAL_PROBE_SESSION
      SIMCTL_CHILD_JOURNAL_PROBE_SESSION="$(python3 -c 'import uuid; print(uuid.uuid4())')"
      limit 210 xcrun simctl launch "$udid" org.journalqa.widgets.v2 "--journal-proof=combined" > "$diag/launch.txt"
      container="$(python3 "$watcher" session "$diag/available.json" "$udid" "$SIMCTL_CHILD_JOURNAL_PROBE_SESSION" "$diag/launch.txt")"
    else
      container="$(limit 40 xcrun simctl get_app_container "$udid" org.journalqa.widgets.v2 data)"
      [[ -n "$container" ]] || { echo "Missing native probe data container";exit 1; }
      [[ ! -e "$container/Documents/showcase" && ! -e "$container/Documents/full" ]] || { echo "Stale native probe phase directory";exit 1; }
      limit 210 xcrun simctl launch "$udid" org.journalqa.widgets.v2 "--journal-proof=combined"
    fi
    printf '%s\n' "$container/Documents" > "$tmp/documents"
    # One nil-PNG recovery may wait 15s for a cold native render pipeline.
    python3 "$watcher" watch "$container/Documents/showcase" "$out" 150 70
    python3 "$watcher" preview "$out" "$(git rev-parse HEAD)"
  else
    documents=$(cat "$tmp/documents")
    [[ -n "$documents" ]] || { echo "Missing native probe Documents path";exit 1; }
    # The same process is still writing (or has finished) this separate folder.
    # No simctl command is needed to read the actual, atomic outputs.
    python3 "$watcher" watch "$documents/full" "$out" 615 100
  fi
  ;;
 diagnose)
  # On a wedged iPad host, another optional simctl invocation can prevent
  # even diagnostic uploads. Retain the bounded step logs and partial files.
  if ipad_session; then
    echo "Disposable iPad runner: preserving local diagnostics without querying CoreSimulator again."
  elif [[ -s "$tmp/udid" ]];then
    udid=$(cat "$tmp/udid")
    limit 25 xcrun simctl list devices > "$diag/devices-at-end.txt" || true
    limit 25 xcrun simctl spawn "$udid" log show --last 2m --predicate 'process == "Probe"' --style compact > "$diag/probe-runtime.log" || true
    limit 45 xcrun simctl shutdown "$udid" || true
  fi
  ;;
 *) exit 2 ;;
esac
