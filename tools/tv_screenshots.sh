#!/bin/bash
# tv_screenshots.sh: take a series of screenshots of Roku Reef running on the TV (for the README).
#   ROKU_IP=192.168.1.x ROKU_PASS=yourpassword tools/tv_screenshots.sh [outdir] [count] [interval_s]
# A screensaver can't be launched remotely and the developer screenshot tool only captures the dev app, so this installs
# the app build (--app), launches it, waits for the reef to load, takes <count> screenshots <interval_s> apart, then
# reinstalls the screensaver build. Each screenshot makes the TV hitch for ~150 ms, so space them out.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ROKU_IP:?set ROKU_IP to the IP address of the TV}"; : "${ROKU_PASS:?set ROKU_PASS to the Developer Mode password}"
OUT=${1:-/tmp/roku-reef-shots}; N=${2:-10}; GAP=${3:-15}
mkdir -p "$OUT"
tools/deploy_roku.sh --app
echo "waiting for the reef to load..."; sleep 25
for i in $(seq 1 "$N"); do
  R=$(curl -s --max-time 60 --user "rokudev:$ROKU_PASS" --digest -F "mysubmit=Screenshot" -F "archive=" -F "passwd=" "http://$ROKU_IP/plugin_inspect")
  p=$(echo "$R" | grep -o 'pkgs/dev[^"'"'"']*' | head -1)
  f="$OUT/shot_$(printf %02d "$i").jpg"
  curl -s --max-time 60 --user "rokudev:$ROKU_PASS" --digest -o "$f" "http://$ROKU_IP/$p" && echo "$f"
  if [[ $i -lt $N ]]; then sleep "$GAP"; fi
done
echo "reinstalling the screensaver build..."
tools/deploy_roku.sh
