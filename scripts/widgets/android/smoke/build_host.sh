#!/usr/bin/env bash
# Build the separate Android widget host. Never copied into the Journal project/APK.
set -euo pipefail
dir=$(cd "$(dirname "$0")" && pwd)
out=${1:?output directory required}
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:?Android SDK is required}}
platform="$sdk/platforms/android-36/android.jar"
tools="$sdk/build-tools/36.0.0"
mkdir -p "$out/classes" "$out/dex"
test -f "$platform"
"$tools/aapt2" link -I "$platform" --manifest "$dir/AndroidManifest.xml" \
    --min-sdk-version 24 --target-sdk-version 35 -o "$out/unsigned.apk"
javac -encoding UTF-8 -source 8 -target 8 -bootclasspath "$platform" \
    -d "$out/classes" "$dir/ProbeActivity.java"
jar cf "$out/classes.jar" -C "$out/classes" .
"$tools/d8" --min-api 24 --lib "$platform" --output "$out/dex" "$out/classes.jar"
zip -q -j "$out/unsigned.apk" "$out/dex/classes.dex"
"$tools/zipalign" -f 4 "$out/unsigned.apk" "$out/aligned.apk"
keytool -genkeypair -keystore "$out/test-only.jks" -storepass test-only -keypass test-only \
    -alias test-only -dname 'CN=Journal widget test harness' -keyalg RSA -keysize 2048 -validity 15
"$tools/apksigner" sign --ks "$out/test-only.jks" --ks-pass pass:test-only \
    --out "$out/probe.apk" "$out/aligned.apk"
"$tools/apksigner" verify "$out/probe.apk"
