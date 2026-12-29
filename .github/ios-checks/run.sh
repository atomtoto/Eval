#!/bin/bash
# Installs the app on a simulator and drives it: run.sh <simulator name> <test>...
# A test is a class or class/method. The screenshots go to shots/.
set -uo pipefail
device="$1"; shift
only=(); for test in "$@"; do only+=("-only-testing:Checks/$test"); done
here="$(cd "$(dirname "$0")" && pwd)"
udid=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
found = [(runtime, d["udid"]) for runtime, devices in json.load(sys.stdin)["devices"].items() if "iOS" in runtime
         for d in devices if d["name"] == sys.argv[1]]
print(max(found)[1])' "$device")
echo "simulator: $device $udid"
(xcrun simctl boot "$udid"; xcrun simctl bootstatus "$udid" > /dev/null) &
xcodebuild build -project Eval.xcodeproj -scheme Eval -configuration Debug -destination "generic/platform=iOS Simulator" \
  -derivedDataPath build ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO > build.log 2>&1
status=$?
grep -E ": (error|warning): |^error: |BUILD (SUCCEEDED|FAILED)" build.log | grep -v "/SourcePackages/" | sed "s|$PWD/||" | sort -u | head -80
[ $status = 0 ] || exit 1
xcodebuild build-for-testing -project "$here/Checks.xcodeproj" -scheme Checks -destination "id=$udid" \
  -derivedDataPath checks > checks.log 2>&1 || { grep -E "error: " checks.log | sort -u | head -40; tail -20 checks.log; exit 1; }
wait
xcrun simctl install "$udid" build/Build/Products/Debug-iphonesimulator/Eval.app || exit 1
xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 || true
[ -f "$here/formule.png" ] && xcrun simctl addmedia "$udid" "$here/formule.png"
export TEST_RUNNER_EVAL_DATA="$(xcrun simctl get_app_container "$udid" atom.Eval data)"
python3 "$here/watch.py" 2> watch.log &
watcher=$!
xcodebuild test-without-building -project "$here/Checks.xcodeproj" -scheme Checks -destination "id=$udid" \
  -derivedDataPath checks -resultBundlePath result.xcresult "${only[@]}" 2>&1 \
  | python3 -u -c 'import sys, time
for line in sys.stdin.buffer:
    sys.stdout.buffer.write(b"%.1f\t%s" % (time.time(), line)); sys.stdout.flush()' > test.log
status=${PIPESTATUS[0]}
kill $watcher
cut -f2- test.log | grep -E "Test [Cc]ase|error: |^CHECK|\*\* " | sed "s|$PWD/||" | head -200
xcrun xcresulttool export attachments --path result.xcresult --output-path attachments > /dev/null
python3 "$here/report.py"
exit $status
