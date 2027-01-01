#!/usr/bin/env bash
# Disposable hosted workers only. A missing ffprobe must fail before capture.
set -euo pipefail

install_intel_video_tools() {
  # FFmpeg's official download page links to these Intel macOS builds.
  # https://ffmpeg.org/download.html ; https://evermeet.cx/ffmpeg/
  # Both 9.1 ZIP signatures independently checked against publisher fingerprint
  # 20F6EA3E0CFD6B4C53447A73476C4B611A660874, signing subkey
  # 70202E8ED17B372A6D04467B4E7BEC998E920EE1. Pin ZIP and extracted binary.
  # Intel hosted images have no Homebrew bottles: installing from source
  # consumed >90 minutes, before any Journal capture. Never modify system tools.
  : "${RUNNER_TEMP:?Hosted runner temporary directory required}"
  : "${GITHUB_PATH:?GitHub Actions path file required}"
  local install_dir tool zip_sha binary_sha archive
  install_dir=$(mktemp -d "$RUNNER_TEMP/journal-ffmpeg.XXXXXX")
  for tool in ffmpeg ffprobe; do
    case "$tool" in
      ffmpeg)
        zip_sha=9962f7b3c01af9ac89673c91df9ef998343a280ac0857c295e2d2a301820598a
        binary_sha=1e3026f19f8b8d67c5fa0987aa3bac376d45c7b0e0485dc22515fc011546f8c2 ;;
      ffprobe)
        zip_sha=fe81b028c213d6387a5c6b315692b3ceddcd31eb6dae55bbcae257a862573918
        binary_sha=272759075855b9d34a37b60dfef2274f599f12fe97735019aa5c763a2bf89e75 ;;
    esac
    archive="$install_dir/$tool-9.1.zip"
    curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
      --connect-timeout 15 --max-time 120 --retry 1 --retry-max-time 150 \
      --output "$archive" "https://evermeet.cx/ffmpeg/$tool-9.1.zip"
    printf '%s  %s\n' "$zip_sha" "$archive" | shasum -a 256 -c -
    # Extract only the expected member (no archive-controlled filesystem paths).
    unzip -p "$archive" "$tool" > "$install_dir/$tool"
    printf '%s  %s\n' "$binary_sha" "$install_dir/$tool" | shasum -a 256 -c -
    chmod 0700 "$install_dir/$tool"
    rm "$archive"
  done
  # Only publish the directory after both verified executables actually run.
  "$install_dir/ffmpeg" -version
  "$install_dir/ffprobe" -version
  export PATH="$install_dir:$PATH"
  printf '%s\n' "$install_dir" >> "$GITHUB_PATH"
}

if ! command -v ffprobe >/dev/null || ! command -v ffmpeg >/dev/null; then
  [[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]] || {
    echo 'Install FFmpeg and ffprobe before native capture' >&2; exit 1;
  }
  case "$(uname -s)" in
    Darwin)
      if [[ "$(uname -m)" == x86_64 ]]; then
        install_intel_video_tools
      else
        HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 brew install ffmpeg
      fi ;;
    Linux) sudo apt-get update; sudo apt-get install -y --no-install-recommends ffmpeg ;;
    *) echo 'Unsupported hosted video runner' >&2; exit 1 ;;
  esac
fi
command -v ffprobe
command -v ffmpeg
ffprobe -version
ffmpeg -version
