#!/usr/bin/env bash
# Keep the emulator action's script parameter one line: it runs sh -c once per parsed line.
set -euo pipefail
case "${PROFILE:?Android capture profile is required}" in
  smoke)
    # This optional control has its own status receipt. It may return success
    # without a frame, but returns nonzero if the pristine AVD cannot be restored.
    python3 scripts/screenshots/android_app_stock.py capture \
      --input "${RUNNER_TEMP:?Runner temp required}/stock-input" \
      --out "$RUNNER_TEMP/pixel-stock-control"
    ;;
  full) ;;
  *) echo "Unsupported Android capture profile: $PROFILE" >&2; exit 2 ;;
esac
exec python3 scripts/screenshots/android_app.py run capture-app "${RUNNER_TEMP:?Runner temp required}/raw-android"
