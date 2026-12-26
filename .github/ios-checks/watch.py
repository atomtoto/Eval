"""While the checks run, notes how busy the app is, and what it does when that lasts."""
import os, re, subprocess, time


def seconds(text):
    """[[days-]hours:]minutes:seconds"""
    days, _, rest = text.rpartition("-")
    total = 0.0
    for part in rest.split(":"): total = total * 60 + float(part)
    return total + 86400 * int(days or 0)


os.makedirs("samples", exist_ok=True)
known, lasting, taken = {}, 0, 0
with open("busy.log", "w", buffering=1) as log:
    while True:
        processes = subprocess.run(["ps", "-axo", "pid=,time=,command="], capture_output=True, text=True, errors="replace").stdout
        now, current, busy, busiest = time.time(), {}, 0.0, None
        for line in processes.splitlines():
            found = re.match(r"\s*(\d+)\s+([\d:.-]+)\s+/\S.*/Eval\.app/Eval\b", line)
            if not found: continue
            pid, used = found[1], seconds(found[2])
            current[pid] = (now, used)
            if pid in known and (used - known[pid][1]) / (now - known[pid][0]) > busy:
                busy, busiest = (used - known[pid][1]) / (now - known[pid][0]), pid
        log.write(f"{now:.1f} {busy * 100:.0f}\n")
        lasting = lasting + 1 if busy > 0.3 else 0
        if lasting >= 4 and taken < 8:
            subprocess.run(["sample", busiest, "1", "-mayDie", "-file", f"samples/{now:.0f}.txt"], capture_output=True)
            taken, lasting = taken + 1, 0
        known = current
        time.sleep(2)
