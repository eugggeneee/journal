#!/usr/bin/env bash
# Start a single cold AVD only after releasing this job's Gradle builds.
# Public standard Linux GitHub hosts supply 4 vCPU and 16 GB; configure 3
# guest vCPU + 4 GiB, leaving capacity for the software renderer and host.
set -euo pipefail
test "${GITHUB_ACTIONS:-}" = true
test "${RUNNER_ENVIRONMENT:-}" = github-hosted
test "$#" -ge 1
bash "$(dirname "$0")/android_adb.sh" reset
test "$(nproc)" -ge 4
if [[ "$1" == --no-gradle-build ]]; then
  test "$#" -eq 1
  # The split launch consumer never runs Gradle before AVD boot; invoking
  # an unwarmed wrapper here could download a Gradle distribution.
  echo 'Launch-only build ran on a separate producer; no local Gradle build to stop'
else
  for project in "$@"; do
    (cd "$project"; timeout 45s bash ./gradlew --stop)
  done
fi
# Log actual availability, not nominal runner SKU or a performance claim.
echo "Android AVD host: $(nproc) logical CPUs"
grep -E '^(MemTotal|MemAvailable):' /proc/meminfo
# Reserve a conservative 2 GiB of host overhead in addition to guest RAM.
awk '/^MemAvailable:/ {found=1; if ($2 < 6*1024*1024) exit 1} END {if(!found) exit 1}' /proc/meminfo
for resource in cpu memory io; do
  if [[ -r "/proc/pressure/$resource" ]]; then
    echo "$resource pressure:"
    cat "/proc/pressure/$resource"
  fi
done
# ADB is installed/started later by the pinned action pre-emulator hook.
