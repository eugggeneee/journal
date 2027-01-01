#!/usr/bin/env bash
# Keep the emulator action's script parameter one line: it runs sh -c once per parsed line.
set -euo pipefail
case "${PUBLISHED_STOCK_CONTROL:?Explicit published stock-control flag is required}" in
  true|false) ;;
  *) echo "Unsupported published stock-control flag" >&2; exit 2 ;;
esac
case "${PROFILE:?Android capture profile is required}" in
  smoke)
    # Only an actual published release has a stock APK. Candidate smoke must
    # never request, install or report an unavailable published APK control.
    if [[ "$PUBLISHED_STOCK_CONTROL" == true ]]; then
      # The stock control returns nonzero if the pristine AVD cannot be restored.
      python3 scripts/screenshots/android_app_stock.py capture \
        --input "${RUNNER_TEMP:?Runner temp required}/stock-input" \
        --out "$RUNNER_TEMP/pixel-stock-control"
    fi
    ;;
  full)
    [[ "$PUBLISHED_STOCK_CONTROL" == false ]] || { echo "Stock control requires published smoke" >&2; exit 2; }
    ;;
  *) echo "Unsupported Android capture profile: $PROFILE" >&2; exit 2 ;;
esac
exec python3 scripts/screenshots/android_app.py run capture-app "${RUNNER_TEMP:?Runner temp required}/raw-android"
