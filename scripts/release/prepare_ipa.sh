#!/bin/bash
# Keep the requested app group visible to AltStore when it provisions each target.
# This ad hoc signature is replaced on installation.
set -euo pipefail
app="$1"
extension="$app/PlugIns/JournalWidgets.appex"
test -s "$extension/JournalTimerDigits-Regular.ttf"
test -s "$extension/journal-art.json"
cmp assets/fonts/JournalTimerDigits-Regular.ttf "$extension/JournalTimerDigits-Regular.ttf"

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
  codesign --display --entitlements - "$bundle" | python3 -c '
import plistlib,sys
rights = plistlib.loads(sys.stdin.buffer.read())
if rights.get("com.apple.security.application-groups") != ["group.eugggeneee.journal"]:
    raise SystemExit("Отсутствует общая группа Journal")
print("App Group verified", sys.argv[1])
' "$bundle"
done
