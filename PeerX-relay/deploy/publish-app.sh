#!/bin/sh
# Puts an Android build on the relay, so phones offer to update.
#
#   deploy/publish-app.sh <PeerX.apk> <build number> [ios build on TestFlight]
#
# PI (default akhil@raspberrypi.local), PI_KEY (default ~/.ssh/id_pi) and
# PI_APP_DIR (default /var/lib/peerx-relay/app) can be set.
set -eu

apk=${1:?give the APK}
build=${2:?give the build number}
notes="A new version of PeerX is ready, with fixes and improvements."
ios=${3:-0}
PI=${PI:-akhil@raspberrypi.local}
KEY=${PI_KEY:-$HOME/.ssh/id_pi}
DIR=${PI_APP_DIR:-/var/lib/peerx-relay/app}

[ -f "$apk" ] || { echo "No such file: $apk" >&2; exit 1; }
case "$build$ios" in *[!0-9]*) echo "Build numbers are digits only" >&2; exit 1;; esac

size=$(wc -c < "$apk" | tr -d ' ')
sum=$(shasum -a 256 "$apk" | cut -d' ' -f1)
json=$(mktemp)
trap 'rm -f "$json"' EXIT
python3 -c 'import json,sys; print(json.dumps({"build": int(sys.argv[1]), "size": int(sys.argv[2]), "sha256": sys.argv[3], "notes": sys.argv[4][:500], "ios": int(sys.argv[5])}))' "$build" "$size" "$sum" "$notes" "$ios" > "$json"

ssh -i "$KEY" "$PI" "mkdir -p '$DIR'"
# Copied beside the old one and swapped in, so nobody gets half a file.
scp -i "$KEY" "$apk" "$PI:$DIR/PeerX.apk.new"
scp -i "$KEY" "$json" "$PI:$DIR/latest.json.new"
ssh -i "$KEY" "$PI" "cd '$DIR' && chmod 644 PeerX.apk.new latest.json.new && mv PeerX.apk.new PeerX.apk && mv latest.json.new latest.json"
echo "Published build $build ($size bytes)."
