#!/usr/bin/env bash
set -euo pipefail
runtime=$1
app=$2
# Используем отдельное устройство для каждого запуска. Открываем Simulator до ожидания SpringBoard.
device=$(xcrun simctl create "Journal-$runtime" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro "com.apple.CoreSimulator.SimRuntime.iOS-$runtime")
out="$PWD/build/icon-review/iphone-$runtime"
mkdir -p "$(dirname "$out")"
boot() {
  xcrun simctl boot "$device" && open -a "$(xcode-select -p)/Applications/Simulator.app" --args -CurrentDeviceUDID "$device" &&
    python3 - "$device" <<'PY'
import subprocess, sys
subprocess.run(['xcrun', 'simctl', 'bootstatus', sys.argv[1], '-b'], timeout=300, check=True)
PY
}
if ! boot; then
  xcrun simctl shutdown "$device"
  boot
fi
xcrun simctl install "$device" "$app"
xcrun simctl io "$device" screenshot "$out-default.png"
flutter run -d "$device" --no-pub --no-publish-port --use-application-binary="$app" --target scripts/icons/launcher_probe.dart --no-resident
data=$(xcrun simctl get_app_container "$device" eugggeneee.journal data)
wait_for_marker() {
  local pattern=$1
  for attempt in {1..70}; do
    marker=$(find "$data" -name journal-launcher-probe.txt -print -quit)
    if [[ -n "$marker" ]] && grep -Eq "$pattern" "$marker"; then return 0; fi
    sleep 2
  done
  return 1
}
if ! wait_for_marker '^(JOURNAL_PROBE_ACTIVE_TEAL|JOURNAL_LAUNCHER_FAILED.*)$'; then
  xcrun simctl io "$device" screenshot "$out-incomplete.png"
  [[ -z "$marker" ]] || cat "$marker"
  exit 1
fi
if grep -qx 'JOURNAL_PROBE_ACTIVE_TEAL' "$marker"; then
  # Only restart after the persisted production settings and observed UIKit
  # icon are proven. A missing marker or a timed-out request is not success.
  xcrun simctl io "$device" screenshot "$out-confirmation.png"
  xcrun simctl terminate "$device" eugggeneee.journal
  xcrun simctl launch "$device" eugggeneee.journal
  if ! wait_for_marker '^JOURNAL_LAUNCHER_(VERIFIED|FAILED.*)$'; then
    xcrun simctl io "$device" screenshot "$out-relaunch-incomplete.png"
    cat "$marker"
    exit 1
  fi
fi
cat "$marker"
xcrun simctl io "$device" screenshot "$out-app.png"
xcrun simctl terminate "$device" eugggeneee.journal
if grep -qx 'JOURNAL_LAUNCHER_VERIFIED' "$marker"; then
  python3 scripts/icons/launcher_receipt.py "$marker"
  for appearance in light dark; do
    xcrun simctl ui "$device" appearance "$appearance"
    sleep 2
    xcrun simctl io "$device" screenshot "$out-$appearance.png"
  done
elif [[ $runtime == 26-2 ]] && ! grep -qx 'JOURNAL_PROBE_ACTIVE_TEAL' "$marker" && grep -qF 'JOURNAL_LAUNCHER_FAILED current=default' "$marker" && grep -Eq 'App icon: NSPOSIXErrorDomain .+ \(35\)' "$marker"; then
  # iOS 26.2 может отказать в системном диалоге, даже когда установка и конфигурация корректны.
  # Сохраняем точный системный отказ, но он не подтверждает смену и сохранение значка.
  echo "::error::iOS 26.2 returned EAGAIN (35); alternate icon persistence is unverified"
  echo 'iOS 26.2 отказала в смене значка (NSPOSIXErrorDomain 35); сохранение значка не подтверждено.' >> "$GITHUB_STEP_SUMMARY"
  exit 1
else
  exit 1
fi
xcrun simctl shutdown "$device"
