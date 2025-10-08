#!/bin/zsh
# qqclip_watch.sh: monitor QQ temp folder and push newest image path to clipboard.
# Keeps polling the QQ temp directory and when a new image appears, copies its path
# (plaintext) into the macOS clipboard so Command-V pastes the file path.

set -euo pipefail

WATCH_DIR="/Users/apple/Library/Containers/com.tencent.qq/Data/tmp"
POLL_INTERVAL=0.5  # seconds

if [[ ! -d "$WATCH_DIR" ]]; then
  echo "qqclip_watch: directory not found: $WATCH_DIR" >&2
  exit 1
fi

last_seen_path=""
last_seen_mtime=0

find_latest() {
  /usr/bin/find "$WATCH_DIR" -maxdepth 1 -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.gif' -o -iname '*.webp' -o -iname '*.heic' -o -iname '*.tif' -o -iname '*.tiff' -o -iname '*.bmp' \) \
    -print0 | /usr/bin/xargs -0 /usr/bin/stat -f '%m:%N' 2>/dev/null | /usr/bin/sort -rn | /usr/bin/head -n1
}

while true; do
  latest=$(find_latest || true)
  if [[ -n "$latest" ]]; then
    latest_mtime="${latest%%:*}"
    latest_path="${latest#*:}"
    if [[ "$latest_path" != "$last_seen_path" || "$latest_mtime" -gt "$last_seen_mtime" ]]; then
      printf "%s" "$latest_path" | /usr/bin/pbcopy
      echo "$(date '+%H:%M:%S') -> $latest_path"
      last_seen_path="$latest_path"
      last_seen_mtime="$latest_mtime"
    fi
  fi
  /bin/sleep "$POLL_INTERVAL"
done

