"""Prints the steps that took long, with how busy the app was meanwhile, and gathers the screenshots."""
import json, os, re, shutil, subprocess

busy = [tuple(map(float, line.split())) for line in open("busy.log")] if os.path.exists("busy.log") else []
# Each line of the log starts with the time it was written; the times of the steps count from the start of their test.
tests, current = [], None
for line in open("test.log", errors="replace"):
    stamp, _, text = line.rstrip("\n").partition("\t")
    started = re.match(r"Test Case '-\[\S+ (\w+)\]' started", text)
    if started: tests.append(current := {"name": started[1], "steps": [], "start": None})
    step = re.match(r"\s*t =\s*([\d.]+)s (.*)", text)
    if step and current:
        time = float(step[1])
        current["steps"].append((time, step[2].strip()))
        start = float(stamp) - time
        current["start"] = min(start, current["start"] or start)
for test in tests:
    steps = test["steps"]
    for index in range(1, len(steps)):
        (before, what), (after, then) = steps[index - 1], steps[index]
        if after - before <= 6: continue
        used = [share for at, share in busy if test["start"] + before + 2 < at <= test["start"] + after]
        shares = f"app at {sum(used) / len(used):.0f} % (at most {max(used):.0f} %)" if used else "app not seen"
        earlier = " < ".join(text[:60] for _, text in reversed(steps[max(0, index - 4):index - 1]))
        print(f"SLOW {after - before:5.0f} s  {shares}  {test['name']}: {what[:90]}  [then {then[:60]}]  [before: {earlier}]")

shutil.rmtree("shots", ignore_errors=True)
os.makedirs("shots")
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
samples = sorted(os.listdir("samples")) if os.path.isdir("samples") else []
for name in samples: shutil.copy("samples/" + name, "shots/sample-" + name)
print(len(os.listdir("shots")), "files in shots/,", len(samples), "samples")
