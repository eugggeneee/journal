#!/usr/bin/env bash
# Native SwiftUI simulator renders of the production face (not SpringBoard).
set -euo pipefail
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
sdkver="$(xcrun --sdk iphonesimulator --show-sdk-version)"
(( ${sdkver%%.*} >= 27 )) || { echo "SDK 27 is required for the true portrait XL family; got $sdkver" >&2; exit 1; }
# The projected academic day follows Minsk; personal records use the device's date.
# Compile the independent truth oracle against the same production projection files.
xcrun --sdk macosx swiftc -O scripts/widgets/WidgetRefreshCore.swift scripts/widgets/WidgetProjection.swift \
  scripts/widgets/ios_v2/{JournalBoard,JournalDaySegments}.swift test/project/widget_schedule_truth_v2.swift -o "$tmp/content-truth"
TZ=America/Los_Angeles "$tmp/content-truth" | tee "$tmp/apple-truth.txt"
xcrun --sdk macosx swiftc -O scripts/widgets/WidgetRefreshCore.swift scripts/widgets/WidgetProjection.swift \
  scripts/widgets/ios_v2/{JournalBoard,JournalDaySegments}.swift test/project/widget_russian_copy_v2.swift -o "$tmp/russian-copy"
TZ=America/Los_Angeles "$tmp/russian-copy" test/fixtures/widgets/v2/home.json | tee "$tmp/russian-copy.txt"
python3 scripts/acceptance/prepare.py apple --out "$tmp"
xcrun swiftc -parse-as-library -sdk "$sdk" -target "$(uname -m)-apple-ios17.0-simulator" \
  -D JOURNAL_WIDGET_PROBE -D JOURNAL_IOS27_SDK "$tmp/Extension.swift" "$tmp/Probe.swift" -o "$tmp/Probe.app/Probe"
codesign --force --sign - "$tmp/Probe.app"
for family in iPhone iPad; do
  udid=$(xcrun simctl list devices available -j | python3 -c 'import json,sys
model=sys.argv[1]
c=[d["udid"] for sdk,ds in json.load(sys.stdin)["devices"].items() if ".iOS-27-" in sdk for d in ds if d.get("isAvailable") and d["name"].startswith(model)]
if not c: raise SystemExit("Required iOS 27 "+model+" Simulator not installed")
print(c[0])' "$family")
  xcrun simctl boot "$udid" || xcrun simctl list devices | grep "$udid.*Booted"
  xcrun simctl bootstatus "$udid" -b
  xcrun simctl uninstall "$udid" org.journalqa.widgets.v2 >/dev/null 2>&1 || true
  xcrun simctl install "$udid" "$tmp/Probe.app"
  xcrun simctl launch "$udid" org.journalqa.widgets.v2
  docs="$(xcrun simctl get_app_container "$udid" org.journalqa.widgets.v2 data)/Documents"
  for ((i=0;i<360;i++)); do
      [[ ! -f "$docs/failed.txt" ]] || { cat "$docs/failed.txt" >&2;exit 1; }
      [[ ! -e "$docs/done.txt" ]] || break
      sleep 1
  done
  test -s "$docs/done.txt"
  mkdir -p "evidence/$family"; cp -R "$docs/." "evidence/$family/"; cp "$tmp/apple-truth.txt" "$tmp/russian-copy.txt" "evidence/$family/"
  { xcrun simctl list devices | grep "$udid"; xcrun simctl getenv "$udid" SIMULATOR_RUNTIME_VERSION; xcodebuild -version; } > "evidence/$family/device.txt"
  xcrun simctl shutdown "$udid"
done
