#!/usr/bin/env bash
# Disposable hosted workers only. A missing ffprobe must fail before capture.
set -euo pipefail
if ! command -v ffprobe >/dev/null || ! command -v ffmpeg >/dev/null; then
  [[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]] || {
    echo 'Install FFmpeg and ffprobe before native capture' >&2; exit 1;
  }
  case "$(uname -s)" in
    Darwin) HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 brew install ffmpeg ;;
    Linux) sudo apt-get update; sudo apt-get install -y --no-install-recommends ffmpeg ;;
    *) echo 'Unsupported hosted video runner' >&2; exit 1 ;;
  esac
fi
command -v ffprobe
command -v ffmpeg
ffprobe -version
ffmpeg -version
