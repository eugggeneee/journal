#!/usr/bin/env bash
set -euo pipefail
tool=scripts/screenshots/widgets
# Isolate this job's hardware catalog from preinstalled emulator preferences.
manager="$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager"
export ANDROID_USER_HOME="$RUNNER_TEMP/pixel10-config"
mkdir -p "$ANDROID_USER_HOME"
echo "ANDROID_USER_HOME=$ANDROID_USER_HOME" >> "$GITHUB_ENV"
if ! "$manager" list device | grep -A2 '"pixel_10"'; then
  cp "$tool/pixel-10.xml" "$ANDROID_USER_HOME/devices.xml"
  "$manager" list device | tee "$RUNNER_TEMP/profiles.txt"
  grep -A2 '"pixel_10"' "$RUNNER_TEMP/profiles.txt"
fi
echo 'device=pixel_10' >> "$GITHUB_OUTPUT"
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
