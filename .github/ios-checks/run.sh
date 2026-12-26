#!/bin/bash
# Installs the app on a simulator and drives it: run.sh <simulator name> <test class> [<result folder>]
# The screenshots go to shots/.
set -uo pipefail
device="$1"; checks="$2"
here="$(cd "$(dirname "$0")" && pwd)"
udid=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
found = [(runtime, d["udid"]) for runtime, devices in json.load(sys.stdin)["devices"].items() if "iOS" in runtime
         for d in devices if d["name"] == sys.argv[1]]
print(max(found)[1])' "$device")
echo "simulator: $device $udid"
(xcrun simctl boot "$udid"; xcrun simctl bootstatus "$udid" > /dev/null) &
xcodebuild build -project Eval.xcodeproj -scheme Eval -configuration Debug -destination "generic/platform=iOS Simulator" \
  -derivedDataPath build ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO > build.log 2>&1 || { grep -E "error: " build.log | sort -u | head -40; exit 1; }
xcodebuild build-for-testing -project "$here/Checks.xcodeproj" -scheme Checks -destination "id=$udid" \
  -derivedDataPath checks > checks.log 2>&1 || { grep -E "error: " checks.log | sort -u | head -40; tail -20 checks.log; exit 1; }
wait
xcrun simctl install "$udid" build/Build/Products/Debug-iphonesimulator/Eval.app || exit 1
xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 || true
[ -f "$here/formule.png" ] && xcrun simctl addmedia "$udid" "$here/formule.png"
export TEST_RUNNER_EVAL_DATA="$(xcrun simctl get_app_container "$udid" atom.Eval data)"
echo "data: $TEST_RUNNER_EVAL_DATA"
xcodebuild test-without-building -project "$here/Checks.xcodeproj" -scheme Checks -destination "id=$udid" \
  -derivedDataPath checks -resultBundlePath result.xcresult -only-testing:"Checks/$checks" > test.log 2>&1
status=$?
grep -E "Test [Cc]ase|error: |^CHECK|\*\* " test.log | sed "s|$PWD/||" | head -200
xcrun xcresulttool export attachments --path result.xcresult --output-path attachments > /dev/null
python3 - <<'PY'
import json, os, re, subprocess
os.makedirs("shots", exist_ok=True)
for test in json.load(open("attachments/manifest.json")):
    for a in test["attachments"]:
        name = re.sub(r"_\d+_[0-9A-F-]{36}(?=\.)", "", a["suggestedHumanReadableName"])
        source = "attachments/" + a["exportedFileName"]
        if name.endswith(".png"):
            out = "shots/" + name.replace(".png", ".jpg").replace("/", "-")
            subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "70", "-Z", "1500", source, "--out", out],
                           stdout=subprocess.DEVNULL)
        else:
            os.replace(source, "shots/" + name.replace("/", "-"))
print(len(os.listdir("shots")), "files in shots/")
PY
exit $status
