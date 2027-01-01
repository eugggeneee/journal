# Disposable CI AVD only. Nothing here dismisses or clears an ANR.
android_no_anr(){
  local target=$1
  timeout 8s adb logcat -b events -d -v threadtime -s am_anr > "$target" || return 1
  if grep -E '[[:space:]]am_anr[[:space:]]*:' "$target" >&2;then
    echo "ANR on the probe AVD (app or OS); rejecting native evidence" >&2
    return 1
  fi
}

android_fresh_dump(){
  local target=$1 remote=/data/local/tmp/journal-v2-current-editor.xml
  # The same editor can be reopened in a different state. A failed dump
  # must never expose an earlier hierarchy at either end of the transfer.
  : > "$target" || return 1
  timeout 5s adb shell rm -f "$remote" || return 1
  timeout 20s adb shell uiautomator dump "$remote" >/dev/null || return 1
  if ! timeout 5s adb exec-out cat "$remote" > "$target";then
    : > "$target";return 1
  fi
  test -s "$target"
}
