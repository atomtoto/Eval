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
xcodebuild test-without-building -project "$here/Checks.xcodeproj" -scheme Checks -destination "id=$udid" \
  -derivedDataPath checks -resultBundlePath result.xcresult "${only[@]}" > test.log 2>&1
status=$?
grep -E "Test [Cc]ase|error: |^CHECK|\*\* " test.log | sed "s|$PWD/||" | head -200
xcrun xcresulttool export attachments --path result.xcresult --output-path attachments > /dev/null
python3 - <<'PY'
import json, os, re, subprocess
# The steps that took long: the app was busy, or the simulator slow.
last = None
for line in open("test.log", errors="replace"):
    step = re.match(r"\s*t =\s*([\d.]+)s (.*)", line)
    if not step: continue
    time = float(step.group(1))
    if last and time - last[0] > 6: print(f"SLOW {time - last[0]:5.0f} s  {last[1].strip()}  [then {step.group(2).strip()}]")
    last = (time, step.group(2))
os.makedirs("shots", exist_ok=True)
for test in json.load(open("attachments/manifest.json")):
    for a in test["attachments"]:
        name = re.sub(r"_\d+_[0-9A-F-]{36}(?=\.)", "", a["suggestedHumanReadableName"])
        # Artifacts refuse these characters in names.
        name = re.sub(r'["<>|*?:/\\]', "-", name)
        source = "attachments/" + a["exportedFileName"]
        if name.endswith(".png"):
            subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "70", "-Z", "1500", source,
                            "--out", "shots/" + name.replace(".png", ".jpg")], stdout=subprocess.DEVNULL)
        elif "tree" in name:
            os.replace(source, "shots/" + name)
print(len(os.listdir("shots")), "files in shots/")
PY
exit $status
