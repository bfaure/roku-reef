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
# whatever happens, put Roku Reef back afterwards
trap 'echo; echo "putting Roku Reef back as the screensaver..."; tools/deploy_roku.sh || tools/deploy_roku.sh' EXIT
LOG=/tmp/clownfish-perf.log; MEM=/tmp/clownfish-mem.log; : > "$LOG"; : > "$MEM"
[[ -f clownfish/roku/images/meta.json ]] || python3 clownfish/tools/make_test_assets.py
APP=clownfish/roku tools/deploy_roku.sh --app
# connect to the console right after launch (installing resets any earlier connection); the benchmark's first
# result comes 15 s in, so nothing is missed
(nc "$ROKU_IP" 8085 > "$LOG" 2>&1 &)
echo "benchmark running (about 2 minutes)..."
sleep 112
(echo "r2d2_bitmaps"; sleep 3) | nc "$ROKU_IP" 8080 > "$MEM" 2>&1 || true
# the benchmark's results panel, as a screenshot
R=$(curl -s --max-time 60 --user "rokudev:$ROKU_PASS" --digest -F "mysubmit=Screenshot" -F "archive=" -F "passwd=" "http://$ROKU_IP/plugin_inspect" || true)
p=$(echo "$R" | grep -o 'pkgs/dev[^"'"'"']*' | head -1)
[[ -n $p ]] && curl -s --max-time 60 --user "rokudev:$ROKU_PASS" --digest -o /tmp/clownfish-bench.jpg "http://$ROKU_IP/$p" && echo "screenshot: /tmp/clownfish-bench.jpg"
sleep 2
pkill -f "nc $ROKU_IP 8085" || true
echo; echo "=== results ==="; grep -a -E "clown:|rror" "$LOG" | tail -40 || true; grep -a "Available" "$MEM" | head -1 || true
echo "(full log: $LOG)"
