set -euo pipefail
python3 scripts/acceptance/prepare.py apple
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun swiftc -parse-as-library -sdk "$sdk" -target "$(uname -m)-apple-ios17.0-simulator" Probe.swift -o Probe.app/Probe
codesign --force --sign - Probe.app
mkdir -p evidence
for model in iPhone iPad; do
  udid=$(xcrun simctl list devices available -j | python3 -c 'import json,sys
devices=json.load(sys.stdin)["devices"]
print(next(d["udid"] for k,v in reversed(list(devices.items())) if "iOS" in k for d in v if d["name"].startswith(sys.argv[1])))' "$model")
  xcrun simctl boot "$udid" || xcrun simctl list devices | grep "$udid.*Booted"
  xcrun simctl bootstatus "$udid" -b
  xcrun simctl install "$udid" Probe.app
  xcrun simctl launch "$udid" org.journalqa.cards
  src="$(xcrun simctl get_app_container "$udid" org.journalqa.cards data)/Documents"
  for i in {1..120}; do test ! -f "$src/done.txt" || break; sleep 1; done
  cp -R "$src" "evidence/$model"
  xcrun simctl list devices | grep "$udid" > "evidence/$model/device.txt"
  xcrun simctl getenv "$udid" SIMULATOR_RUNTIME_VERSION >> "evidence/$model/device.txt"
  test -s "$src/done.txt"
  xcrun simctl shutdown "$udid"
done
