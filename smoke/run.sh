#!/bin/bash
# Starts the app in the iOS Simulator, checks that the browser finds an MKV and that an MKV plays.
# usage: smoke/run.sh path/to/MKVCast.app output-folder
set -euo pipefail
APP=$1; OUT=$2; ID=io.github.afraaz1.mkvcast; HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT"
python3 "$HERE/server.py" > "$OUT/server.log" 2>&1 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null || true' EXIT

DEVICE=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
all = json.load(sys.stdin)["devices"]
print(next(d["udid"] for r in sorted(all, reverse=True) if "iOS" in r for d in all[r] if d["name"].startswith("iPhone 1")))')
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl install "$DEVICE" "$APP"

# run <name> <seconds> <arguments...>
run() {
  local name=$1 seconds=$2; shift 2
  xcrun simctl launch --console --terminate-running-process "$DEVICE" $ID -printLog YES "$@" > "$OUT/$name.log" 2>&1 &
  sleep "$seconds"
  xcrun simctl io "$DEVICE" screenshot "$OUT/$name.png"
}
run start 20
run browser 25 -openPage http://127.0.0.1:8123/index.html
run player 40 -playURL http://127.0.0.1:8123/movie.mkv
xcrun simctl terminate "$DEVICE" $ID || true

grep -q "found MKV (link)" "$OUT/browser.log" || { echo "The browser did not find the linked MKV"; exit 1; }
grep -Eq "playing t=[1-9][0-9]*\.[0-9] route=loopback" "$OUT/player.log" || { echo "The MKV did not play"; tail -60 "$OUT/player.log"; exit 1; }
echo "Smoke test passed"
