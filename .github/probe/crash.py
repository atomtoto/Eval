"""The reason of a crash report and the frames that lead to it."""
import json, sys

text = open(sys.argv[1], encoding="utf-8").read()
header, body = text.split("\n", 1)
report = json.loads(body)
print("CRASH", json.loads(header).get("timestamp"), report.get("exception"), report.get("termination", {}).get("indicator"))
for key in ("asi", "lastExceptionBacktrace"):
    value = report.get(key)
    if key == "asi" and value: print("CRASH", json.dumps(value)[:1500])
images = report.get("usedImages", [])
def show(frames, label):
    for frame in (frames or [])[:60]:
        name = images[frame["imageIndex"]].get("name") if frame.get("imageIndex", -1) < len(images) else "?"
        print("CRASH", label, name, frame.get("symbol") or hex(frame.get("imageOffset", 0)), frame.get("sourceFile", ""), frame.get("sourceLine", ""))
show(report.get("lastExceptionBacktrace"), "thrown")
for thread in report.get("threads", []):
    if thread.get("triggered"): show(thread.get("frames"), "crashed")
