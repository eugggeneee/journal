#!/usr/bin/env bash
set -euo pipefail
# Icon Composer и компилятор ресурсов должны принадлежать одному Xcode.
# Для нового WidgetFamily iOS 27 нельзя молча выбрать SDK 26.
major="${JOURNAL_XCODE_MAJOR:-}"
current="$(xcode-select -p)/../.."
if [[ -n "$major" ]]; then
  [[ "$major" =~ ^[0-9]+$ ]] || { echo 'Некорректный Xcode major' >&2; exit 1; }
  candidates=("$current" /Applications/Xcode_"${major}"*.app /Applications/Xcode.app)
else
  candidates=(/Applications/Xcode_26.3.app "$current" /Applications/Xcode_26*.app)
fi
for app in "${candidates[@]}"; do
  if [[ -x "$app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool" ]]; then
    developer="$app/Contents/Developer"
    if [[ -n "$major" ]]; then
      # xcodebuild can emit its version and build on distinct writes. Closing
      # stdout after the first line can abort Foundation on a broken pipe.
      version_output="$(DEVELOPER_DIR="$developer" xcodebuild -version)"
      version="${version_output%%$'\n'*}"
      [[ "$version" == "Xcode $major" || "$version" == "Xcode $major."* ]] || continue
    fi
    sudo xcode-select --switch "$developer"
    xcodebuild -version
    exit 0
  fi
done
echo "На сборщике не найден Xcode${major:+ $major} с Icon Composer" >&2
exit 1
