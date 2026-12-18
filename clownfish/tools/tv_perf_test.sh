#!/bin/bash
# tv_perf_test.sh: measure the clownfish app on the TV, then put Roku Reef back as the screensaver.
#   ROKU_IP=192.168.1.x ROKU_PASS=yourpassword clownfish/tools/tv_perf_test.sh
# Installs the clownfish app build (Developer Mode holds one app, so this replaces Roku Reef for a few minutes),
# launches it and records its debug console while it runs its benchmark: backdrop only, then one tentacle layer at a
# time, then the fish, 15 s each (frame rate, script time per frame, worst frame). At the end (with the fish on) it also
# records texture memory. Then it reinstalls Roku Reef as the screensaver. The log is saved to /tmp/clownfish-perf.log.
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${ROKU_IP:?set ROKU_IP to the IP address of the TV}"; : "${ROKU_PASS:?set ROKU_PASS to the Developer Mode password}"
LOG=/tmp/clownfish-perf.log; : > "$LOG"
[[ -f clownfish/roku/images/meta.json ]] || python3 clownfish/tools/make_test_assets.py
# start listening to the console before the app launches, so nothing is missed
(nc "$ROKU_IP" 8085 > "$LOG" 2>&1 &) ; sleep 1
APP=clownfish/roku tools/deploy_roku.sh --app
echo "benchmark running (about 2 minutes)..."
sleep 100
{ echo; echo "=== r2d2_bitmaps (texture memory) ==="; } >> "$LOG"
(echo "r2d2_bitmaps"; sleep 3) | nc "$ROKU_IP" 8080 >> "$LOG" 2>&1 || true
sleep 15
pkill -f "nc $ROKU_IP 8085" || true
echo; echo "=== results ==="; grep -E "clown:|BENCH|HITCH|Available|Used|Max" "$LOG" | tail -40
echo; echo "putting Roku Reef back as the screensaver..."
tools/deploy_roku.sh
echo "done (full log: $LOG)"
