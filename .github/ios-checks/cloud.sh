#!/bin/bash
# Synchronizes two libraries through a plain folder on a simulator: cloud.sh <simulator name>
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
python3 "$here/cloud_probe.py" || exit 1
udid=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
found = [(runtime, d["udid"]) for runtime, devices in json.load(sys.stdin)["devices"].items() if "iOS" in runtime
         for d in devices if d["name"] == sys.argv[1]]
print(max(found)[1])' "$1")
(xcrun simctl boot "$udid"; xcrun simctl bootstatus "$udid" > /dev/null) &
xcodebuild build -project Eval.xcodeproj -scheme Eval -configuration Debug -destination "generic/platform=iOS Simulator" \
  -derivedDataPath build ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO > build.log 2>&1
status=$?
grep -E ": (error|warning): |^error: |BUILD (SUCCEEDED|FAILED)" build.log | grep -v "/SourcePackages/" | sed "s|$PWD/||" | sort -u | head -40
[ $status = 0 ] || exit 1
wait
xcrun simctl install "$udid" build/Build/Products/Debug-iphonesimulator/Eval.app || exit 1
data="$(xcrun simctl get_app_container "$udid" atom.Eval data)"
xcrun simctl launch "$udid" atom.Eval -probeCloud -AppleLanguages "(fr)" -AppleLocale fr_FR
for _ in $(seq 1 24); do grep -q "PROBE end" "$data/Library/cloud.log" 2> /dev/null && break; sleep 5; done
cat "$data/Library/cloud.log"
grep -q "PROBE end" "$data/Library/cloud.log" && ! grep -q "PROBE FAIL" "$data/Library/cloud.log"
