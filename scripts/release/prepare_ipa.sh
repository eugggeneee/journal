#!/bin/bash
# Prepare an ad-hoc app and its ActivityKit-only presentation target for
# AltStore/SideStore re-signing. Neither requests a shared data container.
set -euo pipefail
app=${1:?Runner.app required}
extension="$app/PlugIns/JournalTracking.appex"
test -x "$app/Runner"
test -x "$extension/JournalTracking"
shopt -s nullglob
for framework in "$app"/Frameworks/*.framework "$extension"/Frameworks/*.framework; do
  codesign --force --sign - --timestamp=none "$framework"
done
for bundle in "$extension" "$app"; do
  codesign --force --sign - --timestamp=none "$bundle"
  codesign --verify --deep --strict "$bundle"
done
