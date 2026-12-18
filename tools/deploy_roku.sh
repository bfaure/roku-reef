#!/bin/bash
# deploy_roku.sh: bake the Roku images (if needed), package roku/ and sideload it onto a Roku in Developer Mode.
#   ROKU_IP=192.168.1.x ROKU_PASS=yourpassword tools/deploy_roku.sh [--app] [--bake]
#   APP=clownfish/roku tools/deploy_roku.sh ...   deploys another app folder (default roku/, Roku Reef)
# Default build is the SCREENSAVER: manifest keeps `title` + `screensaver_title` (the name shown in the list), source keeps
# only RunScreenSaver(). Tested on a TCL Roku TV (Roku OS 16.0.4): the package only appears in Settings > Theme >
# Screensavers with no Main()/mm_icon (an app with an in-app screensaver isn't listed) and no splash_* keys at all.
# --app builds the home-screen app instead (Main() + icon; launchable, handy for testing, but not in the screensaver list).
# The TV's storage only fits one large package, so the previous dev app is deleted first.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ROKU_IP:?set ROKU_IP to the IP address of the TV}"; : "${ROKU_PASS:?set ROKU_PASS to the Developer Mode password}"
MODE=saver; BAKE=0; APP=${APP:-roku}; NAME=$(grep '^title=' "$APP/manifest" | cut -d= -f2)
for a in "$@"; do case "$a" in --app) MODE=app;; --bake) BAKE=1;; esac; done
if [[ $APP == roku ]] && [[ $BAKE == 1 || ! -f roku/images/meta.json ]]; then python3 tools/bake_roku.py; fi
if [[ ! -f $APP/images/meta.json ]]; then echo "$APP/images/meta.json missing: generate the images first" >&2; exit 1; fi
BUILD=/tmp/roku-reef-build; rm -rf "$BUILD"; cp -R "$APP" "$BUILD"
if [[ $MODE == saver ]]; then
  python3 - "$BUILD" <<'PY'
import sys,re
b=sys.argv[1]
m=open(b+'/manifest').read(); m='\n'.join(l for l in m.splitlines() if not l.startswith(('mm_icon','splash_')))+'\n'; open(b+'/manifest','w').write(m)
s=open(b+'/source/main.brs').read(); s=re.sub(r'sub Main\(\)\n.*?end sub\n\n','',s,flags=re.S); open(b+'/source/main.brs','w').write(s)
PY
fi
rm -f /tmp/roku-reef.zip; (cd "$BUILD" && zip -q -r -9 /tmp/roku-reef.zip . -x "*.DS_Store"); echo "$MODE package: $(du -h /tmp/roku-reef.zip | cut -f1)"
curl -s --max-time 120 --user "rokudev:$ROKU_PASS" --digest -F "mysubmit=Delete" -F "archive=" "http://$ROKU_IP/plugin_install" > /dev/null || true
# (a ~40 MB upload over Wi-Fi can take several minutes; say so if it fails instead of exiting silently)
RESP=$(curl -s --max-time 900 --user "rokudev:$ROKU_PASS" --digest -F "mysubmit=Install" -F "archive=@/tmp/roku-reef.zip" "http://$ROKU_IP/plugin_install" || true)
echo "$RESP" | grep -o '"text":"[^"]*"' | sed 's/"text":/  /' || true
if ! echo "$RESP" | grep -q "Install Success"; then echo "INSTALL FAILED (no 'Install Success' from the TV; run it again)" >&2; exit 1; fi
if [[ $MODE == app ]]; then curl -s -d '' "http://$ROKU_IP:8060/launch/dev" > /dev/null && echo "launched (debug console: nc $ROKU_IP 8085)"
else echo "installed as a screensaver: Settings > Theme > Screensavers > $NAME (debug console: nc $ROKU_IP 8085)"; fi
