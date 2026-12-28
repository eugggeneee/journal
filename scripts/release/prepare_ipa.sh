#!/bin/bash
# Keep the requested app group visible to AltStore when it provisions each target.
# This ad hoc signature is replaced on installation.
set -euo pipefail
app="$1"
extension="$app/PlugIns/JournalWidgets.appex"
test -s "$extension/JournalTimerDigits-Regular.ttf"
test ! -e "$extension/RobotoFlex.ttf"
test ! -e "$extension/journal-art.json"
cmp assets/fonts/JournalTimerDigits-Regular.ttf "$extension/JournalTimerDigits-Regular.ttf"
python3 - "$extension/Info.plist" <<'PYPLIST'
import plistlib
import sys
with open(sys.argv[1], "rb") as file:
    info = plistlib.load(file)
if info.get("UIAppFonts") != ["JournalTimerDigits-Regular.ttf"]:
    raise SystemExit("Incorrect WidgetKit font resource declaration")
PYPLIST

for framework in "$app"/Frameworks/*.framework; do
  codesign --force --sign - --timestamp=none "$framework"
done
for target in JournalWidgets Runner; do
  bundle="$app"
  if [[ "$target" == JournalWidgets ]]; then bundle="$extension"; fi
  codesign --force --sign - --timestamp=none --generate-entitlement-der \
    --entitlements "ios/$target/Widgets.entitlements" "$bundle"
done
for bundle in "$extension" "$app"; do
  codesign --verify --strict "$bundle"
  python3 scripts/release/verify_group.py "$bundle"
done
# The production Swift reader is used by both targets, so verify its discovery
# against the actual signed Mach-O executables, not only synthetic fixtures.
(
  temp=$(mktemp -d)
  trap 'rm -rf "$temp"' EXIT
  cat scripts/widgets/WidgetStore.swift test/project/widget_store.swift > "$temp/WidgetStoreTest.swift"
  xcrun swift "$temp/WidgetStoreTest.swift" "$app/Runner" "$extension/JournalWidgets"
)
