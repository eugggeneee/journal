#!/usr/bin/env bash
# The pinned emulator action installs platform-tools and then executes
# pre-emulator-launch-script, before starting its AVD. Never assume adb is
# present on PATH before that SDK installation.
set -euo pipefail

fail(){ printf '%s\n' "$*" >&2; exit 1; }
[[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]] ||
  fail 'ADB preboot gate requires the disposable GitHub runner'
[[ "${GITHUB_RUN_ID:-}" =~ ^[0-9]+$ && "${GITHUB_RUN_ATTEMPT:-}" =~ ^[0-9]+$ &&
   "${GITHUB_JOB:-}" =~ ^[A-Za-z0-9_-]+$ && -d "${RUNNER_TEMP:-}" ]] ||
  fail 'Missing ADB preboot job identity or runner temp directory'
receipt="$RUNNER_TEMP/journal-adb-preboot-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT-$GITHUB_JOB.ready"

mode=${1:-}
if [[ "$mode" == reset ]]; then
  rm -f -- "$receipt"
  exit
fi
# src/sdk-installer.ts at the pinned action SHA installs platform-tools
# under ANDROID_HOME. Select that binary, never an unrelated PATH entry.
[[ "${ANDROID_HOME:-}" == /* ]] || fail 'ANDROID_HOME is missing or not an absolute SDK path'
adb="$ANDROID_HOME/platform-tools/adb"
[[ -f "$adb" && -x "$adb" ]] || fail "ADB executable missing after SDK installation: $adb"
digest=$(sha256sum -- "$adb")
digest=${digest%% *}
[[ "$digest" =~ ^[0-9a-f]{64}$ ]] || fail 'Cannot identify the SDK adb executable'
expected=$(printf '%s\n' 'journal-adb-preboot-v1' "$GITHUB_RUN_ID:$GITHUB_RUN_ATTEMPT:$GITHUB_JOB" "$adb" "$digest")

case "$mode" in
  start)
    [[ ! -e "$receipt" && ! -L "$receipt" ]] || fail 'Unexpected existing ADB preboot receipt'
    timeout 20s "$adb" version || fail "ADB version probe failed: $adb"
    timeout 20s "$adb" start-server || fail "ADB start-server failed: $adb"
    if [[ "${2:-}" == --host-diagnostics ]]; then
      # SDK and AVD are now installed; this records effective host resources
      # immediately before launch, without affecting the stock guest.
      python3 "$(dirname "$0")/android_preboot_host.py"
    fi
    # This file is created only after the actual command succeeds.
    (umask 077; set -o noclobber; printf '%s\n' "$expected" > "$receipt")
    echo "Preboot ADB ready: $adb ($digest)"
    ;;
  probe)
    [[ -f "$receipt" && ! -L "$receipt" ]] || fail 'Missing successful ADB preboot hook receipt'
    [[ "$(<"$receipt")" == "$expected" ]] || fail 'ADB preboot receipt does not match this job and SDK'
    shift
    (( $# > 0 )) || fail 'Missing native probe command'
    rm -- "$receipt"
    # The action also adds this directory after installing platform-tools.
    # Pin all unqualified adb calls made by the probe to the checked SDK.
    export PATH="$ANDROID_HOME/platform-tools:$PATH"
    exec "$@"
    ;;
  *)
    fail 'Expected reset, start, or probe mode for ADB preboot gate'
    ;;
esac
