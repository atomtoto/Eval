"""Drives the app on an emulator through adb: what it shows, taps, screenshots."""
import collections, json, os, re, subprocess, sys, time, traceback, uuid
import xml.etree.ElementTree as ET

PACKAGE = "com.atom.Eval"
SHOTS = "shots"
failures = []


def adb(*args, binary=False, check=False, timeout=60):
    result = subprocess.run(["adb", *args], capture_output=True, timeout=timeout)
    if check and result.returncode:
        raise RuntimeError(f"adb {' '.join(args)}: {result.stderr.decode()[:300]}")
    return result.stdout if binary else result.stdout.decode(errors="replace")


def shell(command, **options):
    return adb("shell", command, **options)


class Node:
    def __init__(self, element):
        get = element.attrib.get
        self.text = get("text", "")
        self.description = get("content-desc", "")
        self.kind = get("class", "").rsplit(".", 1)[-1]
        self.checked, self.enabled = get("checked") == "true", get("enabled") == "true"
        self.focused, self.selected = get("focused") == "true", get("selected") == "true"
        self.long_clickable = get("long-clickable") == "true"
        self.bounds = tuple(map(int, re.findall(r"-?\d+", get("bounds", "[0,0][0,0]"))))

    @property
    def label(self):
        return self.text or self.description

    @property
    def center(self):
        left, top, right, bottom = self.bounds
        return (left + right) // 2, (top + bottom) // 2

    def __repr__(self):
        return f"{self.kind} « {self.label} » {self.bounds}"


# Looking

def screen():
    """The elements on screen, in order."""
    for _ in range(4):
        out = adb("exec-out", "uiautomator", "dump", "/dev/tty")
        start, end = out.find("<?xml"), out.rfind("</hierarchy>")
        if start >= 0 and end > start:
            return [Node(e) for e in ET.fromstring(out[start:end + 12]).iter("node")]
        time.sleep(0.5)
    # The tree is only read once the screen is quiet: what keeps sending events?
    print("NO TREE", out[:200], events())
    return []


def events(seconds=4):
    """The accessibility events sent meanwhile, by type and app."""
    process = subprocess.Popen(["adb", "shell", "uiautomator", "events"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    try:
        out, _ = process.communicate(timeout=seconds)
    except subprocess.TimeoutExpired:
        process.kill()
        out, _ = process.communicate()
    found = re.findall(r"EventType: (\w+).*?PackageName: ([\w.]+)", out.decode(errors="replace"))
    return dict(collections.Counter(found))


def quiet(what, limit=30, seconds=4):
    """Counts the frames drawn while nothing happens: a caret blinks, and nothing else moves."""
    shell(f"dumpsys gfxinfo {PACKAGE} reset")
    time.sleep(seconds)
    frames = sum(map(int, re.findall(r"Total frames rendered: (\d+)", shell(f"dumpsys gfxinfo {PACKAGE}"))))
    check(frames <= limit, f"{frames} frames in {seconds} s at rest, {what}", stops=False)


def matching(nodes, label=None, containing=None, kind=None):
    found = []
    for node in nodes:
        if label is not None and label not in (node.text, node.description): continue
        if containing is not None and containing not in node.text and containing not in node.description: continue
        if kind is not None and node.kind != kind: continue
        found.append(node)
    return found


def find(label=None, containing=None, kind=None, timeout=6, index=0):
    end = time.time() + timeout
    while True:
        found = matching(screen(), label, containing, kind)
        if len(found) > (index if index >= 0 else -index - 1): return found[index]
        if time.time() > end: return None
        time.sleep(0.3)


def shot(name):
    time.sleep(0.5)
    data = adb("exec-out", "screencap", "-p", binary=True)
    os.makedirs(SHOTS, exist_ok=True)
    # Artifacts refuse these characters in names.
    name = re.sub(r'["<>|*?:/\\]', "-", name)
    with open(f"{SHOTS}/{name}.png", "wb") as file: file.write(data)
    print("CHECK shot", name, flush=True)


class CheckFailed(Exception):
    pass


def check(condition, what, stops=True):
    print("CHECK", "ok" if condition else "FAILED", what, flush=True)
    if condition: return
    failures.append(what)
    shot("FAILED " + what)
    for node in screen():
        if node.label or node.kind == "EditText": print("   ", node)
    if stops: raise CheckFailed(what)


def appears(label=None, what=None, timeout=8, stops=True, **query):
    node = find(label, timeout=timeout, **query)
    check(node is not None, what or f"« {label or query} » is shown", stops)
    return node


def check_there(node, what):
    check(node is not None, what)
    return node


def absent(label=None, what=None, **query):
    time.sleep(0.4)
    check(not matching(screen(), label, **query), what or f"« {label or query} » is gone")


# Acting

def tap(label=None, what=None, index=0, timeout=8, **query):
    node = find(label, timeout=timeout, index=index, **query)
    check(node is not None, what or f"« {label or query} » can be tapped")
    tap_at(*node.center)
    return node


def tap_at(x, y):
    shell(f"input tap {x} {y}")
    time.sleep(0.5)


def press(node, millis=900):
    """A long press."""
    x, y = node.center if isinstance(node, Node) else node
    shell(f"input swipe {x} {y} {x} {y} {millis}")
    time.sleep(0.5)


def swipe(x1, y1, x2, y2, millis=250):
    shell(f"input swipe {x1} {y1} {x2} {y2} {millis}")
    time.sleep(0.6)


def scroll(down=True):
    width, height = size()
    a, b = int(height * 0.75), int(height * 0.35)
    swipe(width // 2, a if down else b, width // 2, b if down else a, 300)


def scroll_to(label, tries=6):
    """Scrolls down to an element."""
    for _ in range(tries):
        node = find(label, timeout=1, index=-1)
        # Not under the bar at the bottom of the screen.
        if node and node.bounds[3] < size()[1] * 0.93: return node
        scroll()
    return find(label, timeout=1, index=-1)


def type_text(text):
    """Types ASCII text; the shell and `input` have their own escapes."""
    escaped = re.sub(r"([\\\"'`$&|;<>()*?#~!\[\]{}])", r"\\\1", text).replace(" ", "%s")
    shell(f"input text {escaped}")
    time.sleep(0.5)


def key(name):
    shell(f"input keyevent KEYCODE_{name}")
    time.sleep(0.5)


def back():
    key("BACK")


def size():
    width, height = map(int, re.findall(r"(\d+)x(\d+)", shell("wm size"))[-1])
    return (height, width) if rotation() in (1, 3) else (width, height)


def rotation():
    return int(shell("settings get system user_rotation").strip() or 0)


def rotate(quarter):
    shell("settings put system accelerometer_rotation 0")
    shell(f"settings put system user_rotation {quarter}")
    time.sleep(2)


def keyboard_is_shown():
    return "mInputShown=true" in shell("dumpsys input_method | grep mInputShown")


# The app and its data

def run_as(command, data=None):
    process = subprocess.run(["adb", "shell", f"run-as {PACKAGE} sh -c '{command}'"], input=data, capture_output=True, timeout=30)
    return process.stdout.decode(errors="replace") + process.stderr.decode(errors="replace")


def stop():
    shell(f"am force-stop {PACKAGE}")


def install_sheets(sheets, language="fr-FR", settings=None):
    """Starts from a new installation, with these sheets; None leaves the one the app creates."""
    shell(f"pm clear {PACKAGE}")
    shell(f"cmd locale set-app-locales {PACKAGE} --user current --locales {language}")
    if sheets is not None:
        run_as("mkdir -p files/Sheets")
        for sheet in sheets:
            identifier = sheet.get("id") or str(uuid.uuid4()).upper()
            date = time.time() - 978307200 - sheet.get("daysAgo", 0) * 86400
            record = {"id": identifier, "source": sheet["source"], "createdAt": date - 60, "modifiedAt": date,
                      "schemaVersion": 2, "automaticTitleAttempted": True}
            if sheet.get("title"): record["customTitle"] = sheet["title"]
            content = sheet.get("raw") or json.dumps(record)
            run_as(f"cat > files/Sheets/{identifier}.json", content.encode())
    for file, values in (settings or {}).items():
        entries = "".join(values)
        run_as(f"mkdir -p shared_prefs; cat > shared_prefs/{file}.xml",
               f"<?xml version='1.0' encoding='utf-8' standalone='yes' ?><map>{entries}</map>".encode())


def launch():
    shell(f"am start -W -n {PACKAGE}/com.atom.eval.MainActivity")
    time.sleep(1.5)


def saved_sources():
    """The text of the sheets as they are on disk."""
    names = [n for n in run_as("ls files/Sheets").split() if n.endswith(".json")]
    sources = {}
    for name in names:
        try:
            record = json.loads(run_as(f"cat files/Sheets/{name}"))
            sources[record.get("customTitle") or name] = record["source"]
        except (ValueError, KeyError):
            pass
    return sources


def crashes():
    return [line for line in adb("logcat", "-d", "-b", "crash").splitlines() if line.strip()]


def run(checks, chosen=None):
    adb("logcat", "-c")
    for name, function in checks:
        if chosen and name not in chosen: continue
        print(f"CHECK case {name}", flush=True)
        began, known = time.time(), len(crashes())
        try:
            function()
        except CheckFailed:
            pass
        except Exception:
            traceback.print_exc()
            failures.append(f"{name}: {sys.exc_info()[1]}")
            shot(f"ERROR {name}")
        finally:
            if rotation() != 0: rotate(0)
        lines = crashes()[known:]
        if lines:
            failures.append(f"{name}: the app crashed")
            print("CHECK CRASH", name)
            print("\n".join(lines[:60]))
        print(f"CHECK end {name} ({time.time() - began:.0f} s)", flush=True)
    print(f"CHECK {len(failures)} failures")
    for failure in failures: print("CHECK  -", failure)
    return 1 if failures else 0
