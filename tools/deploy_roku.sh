#!/bin/bash
# deploy_roku.sh: bake the Roku images (if needed), package roku/ and sideload it onto a Roku in Developer Mode.
#   ROKU_IP=192.168.1.x ROKU_PASS=yourpassword tools/deploy_roku.sh [--saver] [--bake]
# Default build is the app + screensaver: manifest has `title` and `screensaver_title`, source has Main() and
# RunScreenSaver(), so it shows on the home screen and is offered as a screensaver (Settings > Theme > Screensavers).
# --saver builds a screensaver-only package (no home-screen tile), like Roku's own screensaver samples.
# The TV's storage only fits one large package, so the previous dev app is deleted first.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ROKU_IP:?set ROKU_IP to the IP address of the TV}"; : "${ROKU_PASS:?set ROKU_PASS to the Developer Mode password}"
MODE=app; BAKE=0
for a in "$@"; do case "$a" in --saver) MODE=saver;; --bake) BAKE=1;; esac; done
if [[ $BAKE == 1 || ! -f roku/images/meta.json ]]; then python3 tools/bake_roku.py; fi
BUILD=/tmp/roku-reef-build; rm -rf "$BUILD"; cp -R roku "$BUILD"
if [[ $MODE == saver ]]; then
  python3 - "$BUILD" <<'PY'
import sys,re
b=sys.argv[1]
m=open(b+'/manifest').read(); m='\n'.join(l for l in m.splitlines() if not l.startswith('title=') and not l.startswith('mm_icon'))+'\n'; open(b+'/manifest','w').write(m)
s=open(b+'/source/main.brs').read(); s=re.sub(r'sub Main\(\)\n.*?end sub\n\n','',s,flags=re.S); open(b+'/source/main.brs','w').write(s)
PY
fi
rm -f /tmp/roku-reef.zip; (cd "$BUILD" && zip -q -r -9 /tmp/roku-reef.zip . -x "*.DS_Store"); echo "$MODE package: $(du -h /tmp/roku-reef.zip | cut -f1)"
curl -s --max-time 120 --user "rokudev:$ROKU_PASS" --digest -F "mysubmit=Delete" -F "archive=" "http://$ROKU_IP/plugin_install" > /dev/null || true
curl -s --max-time 900 --user "rokudev:$ROKU_PASS" --digest -F "mysubmit=Install" -F "archive=@/tmp/roku-reef.zip" "http://$ROKU_IP/plugin_install" \
  | grep -o '"text":"[^"]*"' | sed 's/"text":/  /'
if [[ $MODE == app ]]; then curl -s -d '' "http://$ROKU_IP:8060/launch/dev" > /dev/null && echo "launched (debug console: nc $ROKU_IP 8085)"
else echo "installed as a screensaver: Settings > Theme > Screensavers > Roku Reef (debug console: nc $ROKU_IP 8085)"; fi
