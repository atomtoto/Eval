#!/bin/bash
# Opens and closes the first line of an empty sheet in several variants on a simulator: focus.sh <simulator name>
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
python3 "$here/focus_probe.py" || exit 1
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
sheets="$data/Library/Application Support/Sheets"
mkdir -p shots
xcrun simctl terminate "$udid" atom.Eval 2> /dev/null
rm -rf "$sheets" "$data/Library/focus.log"; mkdir -p "$sheets"
echo '{"id":"6F9619FF-8B86-4011-B42D-00C04FC964FF","source":"","createdAt":780000000,"modifiedAt":780000060,"schemaVersion":2,"automaticTitleAttempted":true}' \
  > "$sheets/6F9619FF-8B86-4011-B42D-00C04FC964FF.json"
xcrun simctl launch "$udid" atom.Eval -probeFocus -AppleLanguages "(fr)" -AppleLocale fr_FR -com.apple.TipKit.HideAllTips 1
taken=0
for _ in $(seq 1 700); do
  asked=$(grep -c "^SHOT" "$data/Library/focus.log" 2> /dev/null)
  if [ "${asked:-0}" -gt "$taken" ]; then taken=$asked; xcrun simctl io "$udid" screenshot "shots/$taken.png" > /dev/null 2>&1; fi
  grep -q "PROBE end" "$data/Library/focus.log" 2> /dev/null && break
  sleep 1
done
cat "$data/Library/focus.log"
