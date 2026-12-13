#!/usr/bin/env bash
set -euo pipefail
tool=scripts/screenshots/widgets
python3 scripts/project/create_native.py --platforms android
python3 scripts/icons/setup_android.py
src=android/app/src/main
cp "$tool/GalleryActivity.kt" "$src/kotlin/eugggeneee/journal/"
mkdir -p "$src/assets" capture/fonts
cp "$tool/sample.json" "$src/assets/"
sed -i 's|</application>|<activity android:name=".GalleryActivity" android:theme="@android:style/Theme.Material.NoActionBar" android:exported="true"/></application>|' "$src/AndroidManifest.xml"
for name in Medium Bold Black; do cp "$FLUTTER_ROOT/bin/cache/artifacts/material_fonts/Roboto-$name.ttf" "capture/fonts/roboto-${name,,}.ttf"; done
flutter pub get --enforce-lockfile
flutter build apk --debug --no-pub --target-platform android-x64
manager="$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager"
devices=$("$manager" list device)
if ! grep -q '"pixel_10"' <<< "$devices"; then
  mkdir -p "$HOME/.android"
  test ! -f "$HOME/.android/devices.xml"
  cp "$tool/pixel-10.xml" "$HOME/.android/devices.xml"
  devices=$("$manager" list device)
fi
grep -A2 '"pixel_10"' <<< "$devices"
echo 'device=pixel_10' >> "$GITHUB_OUTPUT"
