"""The scenarios of the Android app: checks.py [group]... runs the groups named, or all of them."""
import os, re, sys, time
import xml.etree.ElementTree as ET
from driver import *

RESOURCES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../Android/app/src/main/res")
language = "fr"

ENERGY = {"title": "Énergie cinétique", "source": "m = 80 kg\nv = 5 m/s\nE = 0,5 * m * v² =\np = m * v ="}
READINGS = {"title": "Lectures", "daysAgo": 1, "source": """m = 80 kg
v = 5 m/s
E = 0,5 m v² =
theta = 30
sin(theta) =
a = 200 + 10 % =
b = m * vitesse =
c = v + m =
F = m * a2 ="""}
CURVES = {"title": "Courbes", "daysAgo": 2, "source": """v0 = 12 m/s
t = 0,8 s
h = v0 * t - 0,5 * g * t² =
f(x) = x² - 2x
x1 = 200
y = sqrt(x1 - 100) ="""}
GAS = {"title": "Gaz parfait", "daysAgo": 3, "source": "P = 100000 Pa\nV = 24 L\nn = 1 mol\nP * V = n * R * T\nT ="}
NOTES = {"daysAgo": 40, "source": "# Trajet\nd = 120 km\nt = 1 h 30 min\nd / t → km/h"}
ALL = [ENERGY, READINGS, CURVES, GAS, NOTES]


def L(key, *values):
    """A text of the app, in the language of the scenario."""
    folder = {"en": "values", "fr": "values-fr", "es": "values-es"}[language]
    for element in ET.parse(f"{RESOURCES}/{folder}/strings.xml").getroot():
        if element.get("name") != key: continue
        text = element.text if element.tag == "string" else [i.text for i in element if i.get("quantity") == ("one" if values[0] == 1 else "other")][0]
        text = re.sub(r"\\([\"'@?\\])", r"\1", text).replace("\\n", "\n")
        for index, value in enumerate(values):
            text = re.sub(rf"%({index + 1}\$)?[sd]", str(value), text, count=1)
        return text
    raise KeyError(key)


def start(sheets, tag="fr-FR", settings=None):
    global language
    # Before Android 13 an app has the language of the system, English here.
    if int(shell("getprop ro.build.version.sdk")) < 33: tag = "en-US"
    language = {"fr": "fr", "es": "es"}.get(tag[:2], "en")
    install_sheets(sheets, tag, settings)
    launch()
    check(find(L("sheet_more_actions"), timeout=30) is not None, "the sheet opens")


def lines():
    """The lines of the sheet, from the top."""
    return [n for n in screen() if n.long_clickable and n.description and n.description != L("add_line")]


def show_list():
    back()
    appears(L("sheets_title"), "the list of sheets")


def sheet_menu(key):
    tap(L("sheet_more_actions"))
    tap(L(key))


def clear_field(length=60):
    key("MOVE_END")
    shell("input keyevent " + "67 " * length)


def saved(what, test, timeout=6):
    """Waits for what is on disk to pass a test."""
    end = time.time() + timeout
    while True:
        sources = saved_sources()
        if test(sources): return check(True, what)
        if time.time() > end:
            print("   on disk:", sources)
            return check(False, what)
        time.sleep(0.5)


def undo(notice, what, picture):
    """Undoes what a notice tells. It closes after 6 s, so its button is found in the same look."""
    button, end = None, time.time() + 8
    while button is None and time.time() < end:
        nodes = screen()
        if matching(nodes, notice): button = next(iter(matching(nodes, L("undo"))), None)
    check(button is not None, what)
    shot(picture)
    tap_at(*button.center)


# A: first launch, then the list and its deletions

def first_launch():
    start(None)
    shot("a01 first launch")
    tap_at(*lines()[1].center)
    appears(L("key_equal"), "the = key is in the bar")
    check(keyboard_is_shown(), "the keyboard is up", stops=False)
    quiet("editing a line")
    shot("a02 keyboard bar")
    tap(L("done"))
    scroll()
    shot("a03 end of the example")


def delete_the_open_sheet():
    start(ALL)
    show_list()
    shot("a10 list")
    press(appears("Énergie cinétique"))
    shot("a11 menu of a sheet")
    tap(L("delete"))
    undo(L("sheet_deleted", "Énergie cinétique"), "the notice of the deletion", "a12 deleted, with undo")
    tap("Énergie cinétique", "the sheet is back")
    appears(L("sheet_more_actions"), "it opens")
    time.sleep(1)
    tap_at(*lines()[1].center)
    clear_field()
    type_text("v = 10 m/s")
    shot("a13 editing after the undo")
    tap(L("done"))
    time.sleep(1)
    shot("a14 recalculated after the undo")
    saved("the edit after the undo is saved", lambda s: "v = 10 m/s" in s.get("Énergie cinétique", ""))
    show_list()
    shot("a15 the preview in the list")


def swipe_a_sheet():
    start(ALL)
    show_list()
    row = appears("Lectures")
    width, _ = size()
    swipe(int(width * 0.9), row.center[1], int(width * 0.15), row.center[1], 300)
    undo(L("sheet_deleted", "Lectures"), "the notice of the swipe", "a20 after a swipe")
    time.sleep(3)
    appears("Lectures", "the sheet is back, and stays")
    saved("it is on disk", lambda s: "Lectures" in s)
    shot("a21 after the undo")
    row = appears("Lectures")
    swipe(int(width * 0.9), row.center[1], int(width * 0.15), row.center[1], 300)
    tap(L("list_options"))
    shot("a22 options of the list")
    tap(L("recently_deleted"))
    appears(L("days_left", 30), what="the days left")
    shot("a23 recently deleted")
    tap("Lectures", "the deleted sheet")
    shot("a24 a deleted sheet")
    tap(L("restore"))
    appears(L("sheet_restored"), "the notice of the restoration")
    shot("a25 restored")
    tap(L("close"))
    appears("Lectures", "the sheet is in the list again")


def long_list():
    """What comes back or is found at the top of a list longer than the screen shows."""
    start([{"title": f"Feuille {n}", "daysAgo": n, "source": f"x = {n}"} for n in range(1, 31)])
    show_list()
    press(appears("Feuille 1"))
    tap(L("delete"))
    undo(L("sheet_deleted", "Feuille 1"), "the notice of the deletion", "a40 the first sheet deleted")
    appears("Feuille 1", "the sheet comes back in view")
    shot("a41 it is back")
    scroll()
    tap(kind="EditText", what="the search field")
    type_text("feuille")
    appears("Feuille 1", "a search shows its first result")
    shot("a42 search")


def unreadable():
    start([ENERGY, {"id": "0B5E3C5E-7F0B-4E8B-9C80-3C2A8C1E6F11", "source": "", "raw": '{"id": "0B5E3C5E'}])
    show_list()
    tap(L("unreadable_sheets", 1), "the unreadable sheet is told")
    appears(L("unreadable_sheets_title"), "what it means")
    shot("a30 unreadable sheet")


# B: references, text editor, plots

def references():
    start(ALL)
    show_list()
    tap("Lectures")
    appears(L("sheet_more_actions"), "the older sheet")
    time.sleep(1)
    tap(L("tab_references"))
    shot("b01 references")
    press(appears("Vitesse de la lumière"))
    shot("b02 menu of a constant")
    tap(L("add_to_sheet"))
    appears(containing="Lectures", what="the notice names the sheet")
    shot("b03 added")
    tap(L("show_added_line"))
    appears(L("sheet_more_actions"), "the sheet is shown")
    time.sleep(1.5)
    shot("b04 the line added")
    saved("the line went to the open sheet", lambda s: s["Lectures"].rstrip().endswith("c0 =") and "c0" not in s["Énergie cinétique"])
    tap(L("tab_references"))
    tap("Vitesse de la lumière")
    time.sleep(1)
    shot("b05 a constant")
    back()
    tap(L("units"))
    time.sleep(1)
    shot("b06 units")
    tap(kind="EditText", what="the search of the units")
    type_text("heure")
    press(appears("Heure"))
    tap(L("add_to_sheet"))
    saved("a unit is written with its number", lambda s: s["Lectures"].rstrip().endswith("c0 =\n1 h ="))
    shot("b07 a unit added")


def text_editor():
    start([ENERGY])
    sheet_menu("edit_as_text")
    appears(kind="EditText", what="the text editor")
    key("MOVE_END")
    key("ENTER")
    type_text("x = 2 kg")
    shot("b10 text editor")
    # A touch, since after a key of the keyboard each new window gives its first button the focus.
    tap_at(*appears(kind="EditText").center)
    rotate(1)
    time.sleep(2)
    check(keyboard_is_shown(), "the keyboard stays when the phone turns", stops=False)
    editor = appears(kind="EditText", what="the editor after turning")
    check("x = 2 kg" in editor.text, "the text typed is still there")
    check(editor.focused, "the text keeps its caret", stops=False)
    top, bottom = editor.bounds[1], editor.bounds[3]
    check(bottom - top > 100, f"the text keeps {bottom - top} pixels above the keyboard", stops=False)
    shot("b11 text editor, turned")
    rotate(0)
    time.sleep(2)
    check(keyboard_is_shown(), "the keyboard stays when the phone turns back", stops=False)
    tap(L("hide_keyboard"))
    time.sleep(1)
    check(not keyboard_is_shown(), "the bar hides the keyboard", stops=False)
    editor = appears(kind="EditText", what="the text without the keyboard")
    check("x = 2 kg" in editor.text, "hiding the keyboard keeps the text")
    shot("b14 without the keyboard")
    rotate(1)
    time.sleep(2)
    check(not keyboard_is_shown(), "a hidden keyboard stays hidden when the phone turns", stops=False)
    rotate(0)
    if keyboard_is_shown(): back()
    back()
    appears(L("discard_changes_title"), "Back asks before discarding")
    shot("b12 discard?")
    tap(L("keep_editing"))
    editor = appears(kind="EditText", what="still editing")
    check("x = 2 kg" in editor.text, "nothing was lost")
    tap(L("done"))
    saved("the text is applied", lambda s: "x = 2 kg" in s["Énergie cinétique"])
    time.sleep(1)
    shot("b13 applied")


def plots():
    start([CURVES])
    press(lines()[2])
    shot("b20 menu of a line")
    tap(L("plot_against"))
    shot("b21 variables")
    tap("t")
    appears(L("plot_draw"), "the plot")
    time.sleep(1.5)
    shot("b22 plot")
    fields = matching(screen(), kind="EditText")
    check(len(fields) == 2, "two bounds")
    tap_at(*fields[0].center)
    clear_field(12)
    type_text("5")
    fields = matching(screen(), kind="EditText")
    tap_at(*fields[1].center)
    clear_field(12)
    type_text("1")
    tap(L("plot_draw"))
    appears(L("plot_interval_invalid"), "an invalid interval is told")
    shot("b23 invalid interval")
    if keyboard_is_shown(): back()
    tap(L("close"))
    press(lines()[5])
    tap(L("plot_against"))
    tap("x1")
    appears(L("plot_draw"), "the plot of the root")
    fields = matching(screen(), kind="EditText")
    tap_at(*fields[0].center)
    clear_field(12)
    type_text("1")
    fields = matching(screen(), kind="EditText")
    tap_at(*fields[1].center)
    clear_field(12)
    type_text("50")
    tap(L("plot_draw"))
    appears(L("plot_undefined"), "a curve without values is told")
    shot("b24 no value")
    tap(L("close"))
    press(lines()[3])
    shot("b25 menu of a function")
    tap(containing=L("plot_against").split()[0], what="plot the function")
    appears(L("plot_draw"), "the plot of a function")
    time.sleep(1.5)
    shot("b26 plot of a function")


# C: ruler, corrections, scanner, button, empty sheet, mathematical input

def ruler():
    start([ENERGY])
    press(lines()[1])
    shot("c01 menu of a number")
    tap(L("show_ruler"))
    settings = appears(L("ruler_settings"), "the ruler")
    shot("c02 ruler")
    width, height = size()
    y = (settings.bounds[3] + 60)
    swipe(int(width * 0.7), y, int(width * 0.3), y, 800)
    time.sleep(1)
    shot("c03 after a drag")
    saved("the ruler changed the value", lambda s: "v = 5 m/s" not in s["Énergie cinétique"])
    tap(L("ruler_settings"))
    time.sleep(0.6)
    shot("c04 settings of the ruler")
    tap(L("cancel"))
    back()
    absent(L("ruler_settings"), "Back closes the ruler")


def corrections():
    start([READINGS])
    time.sleep(1)
    shot("c10 advice")
    line = lines()[2]
    left, top, right, bottom = line.bounds
    tap_at(left + (right - left) // 4, bottom - 60)
    time.sleep(1)
    shot("c11 corrected")
    scroll()
    shot("c12 advice, below")
    scroll(down=False)
    tap_at(*lines()[2].center)
    time.sleep(1)
    check(keyboard_is_shown(), "a touch edits the line that has advice", stops=False)
    shot("c13 editing a line with advice")


def add_button():
    start([ENERGY])
    press(appears(L("add_line")), 1200)
    appears(L("scan_formula"), "a long press on + offers the scanner")
    shot("c20 menu of the button")
    back()
    tap(L("add_line"))
    appears(L("key_equal"), "a tap adds a line")
    type_text("Ec = 0,5 * m")
    shot("c21 a new line")
    tap(L("done"))
    saved("the keyboard corrects nothing", lambda s: s["Énergie cinétique"].endswith("\nEc = 0,5 * m"))


def empty_sheet():
    start([{"source": ""}])
    shot("c30 empty sheet")
    tap(L("add_formula"))
    type_text("m = 2 kg")
    key("ENTER")
    type_text("m * 3 m/s^2")
    tap(L("key_equal"))
    shot("c31 typed")
    saved("both lines are saved", lambda s: any("m = 2 kg\nm * 3 m/s" in x for x in s.values()))


def scanner():
    add_picture()
    start([{"title": "Mesures", "source": "d = 12 m"}])
    sheet_menu("scan_formula")
    appears(L("scan_warning_title"), "the warning")
    shot("c40 before the scanner")
    tap(L("scan_continue"))
    time.sleep(2)
    shot("c41 permission")
    deny = next((n for n in screen() if n.text and re.search("Ne pas autoriser|Refuser|Don.t allow|Deny", n.text)), None)
    check(deny is not None, "the system asks for the camera")
    tap_at(*deny.center)
    tap(L("open_settings"), "the refusal is told, with a way to change it")
    time.sleep(2)
    shell(f"pm grant {PACKAGE} android.permission.CAMERA")
    back()
    time.sleep(3)
    shot("c42 permission given in the settings")
    absent(L("open_settings"), "the permission is noticed on return")
    tap(L("scan_choose_photo"))
    time.sleep(3)
    shot("c43 photos")
    width, height = size()
    picture = next((n for n in screen() if re.match("(Photo|Média|Image)[^s]", n.description) and n.bounds[2] - n.bounds[0] > width // 5), None)
    print("   the picture:", picture)
    tap_at(*(picture.center if picture else (width // 6, height * 2 // 5)))
    appears(L("scan_read"), "the photo under the frame", timeout=12)
    shot("c44 the photo")
    tap(L("scan_read"))
    appears(L("sheet_more_actions"), "the sheet again", timeout=20)
    time.sleep(1.5)
    shot("c45 lines read")
    saved("a speed keeps its unit, a product takes its signs",
          lambda s: re.search(r"\nv ?= ?5 m/s\n", s["Mesures"]) and "0,5 * m * v" in s["Mesures"])
    print("   read:", saved_sources())


def add_picture():
    """A photo of formulas in the library of the emulator."""
    folder = os.path.dirname(os.path.abspath(__file__))
    shell("mkdir -p /sdcard/Pictures")
    adb("push", os.path.join(folder, "../ios-checks/formule.png"), "/sdcard/Pictures/formule.png", check=True)
    shell("content call --uri content://media --method scan_volume --arg external_primary")


def math_input():
    start([READINGS], settings={"settings": ['<string name="eval.formulaInput.v1">math</string>',
                                             '<boolean name="eval.lineNumbers.v1" value="true" />']})
    time.sleep(1)
    shot("c50 line numbers")
    tap_at(*lines()[2].center)
    appears(L("key_equal"), "the = key of the mathematical bar")
    quiet("in mathematical input")
    shot("c51 mathematical input")
    tap(L("done"))
    tap(L("add_line"))
    type_text("z = 1/2")
    time.sleep(0.5)
    shot("c52 a fraction")
    tap(L("done"))
    saved("the fraction is saved", lambda s: re.search(r"z ?= ?\(?1\)? ?/ ?\(?2", s["Lectures"]) is not None)
    # A formula wider than the screen keeps its cursor in sight, and a touch brings back a hidden keyboard.
    tap(L("add_line"))
    type_text("w=1+2+3+4+5+6+7+8+9+10+11+12+13+14+15")
    time.sleep(1)
    shot("c53 the end of a long formula")
    back()
    time.sleep(1)
    check(not keyboard_is_shown(), "Back hides the keyboard", stops=False)
    tap_at(*edited_formula("15").center)
    time.sleep(1.5)
    check(keyboard_is_shown(), "a touch of the formula brings it back", stops=False)
    tap(L("done"))
    saved("the long formula is saved", lambda s: "15" in s["Lectures"].splitlines()[-1])
    # Beside a formula, the cursor goes to its end.
    scroll(down=False)
    scroll(down=False)
    tap_at(*lines()[0].center)
    appears(L("key_equal"), "the first line is edited")
    key("MOVE_HOME")
    left, top, right, bottom = edited_formula("80").bounds
    tap_at(right - 40, (top + bottom) // 2)
    type_text("+1kg")
    time.sleep(0.5)
    shot("c54 after a touch beside the formula")
    tap(L("done"))
    saved("the text goes to its end", lambda s: re.match(r"m ?= ?80 ?kg ?\+ ?1 ?kg", s["Lectures"]) is not None)


def quick_returns():
    """Lines typed one after the other, at several paces. Faster than any hand, some keys may be lost while the
    keyboard goes to the next field, but nothing goes elsewhere nor comes twice."""
    names = "abcde"
    keys = " ".join(f"66 {29 + index} 70 {8 + index}" for index in range(len(names))).split()  # Return a=1 Return b=2…
    typed = [f"{name}={index + 1}" for index, name in enumerate(names)]
    long = {"title": "Longue", "source": "\n".join(f"x{index} = {index}" for index in range(40))}
    for mode in ("text", "math"):
        for sheet, pause in ((ENERGY, None), (ENERGY, 0.2), (ENERGY, 0.4), (long, 0.4)):
            start([sheet], settings={"settings": [f'<string name="eval.formulaInput.v1">{mode}</string>']})
            # In the long sheet the new lines come under the keyboard, out of the list on the screen.
            tap_at(*lines()[-1 if sheet is ENERGY else 9].center)
            time.sleep(1.5)
            if pause is None: times = shell("date +%s%3N; input keyevent " + " ".join(keys) + "; date +%s%3N")
            else: times = shell("date +%s%3N; " + f"; sleep {pause}; ".join(f"input keyevent {key}" for key in keys) + "; date +%s%3N")
            time.sleep(1)
            name = f"lines typed, {mode}, {sheet['title']}, {'at once' if pause is None else f'{pause} s after each key'}"
            shot("c60 " + name)
            tap(L("done"))
            time.sleep(2)
            known = [line.replace(" ", "") for line in sheet["source"].splitlines()]
            after = [line.replace(" ", "") for line in saved_sources()[sheet["title"]].splitlines()]
            new = [line for line in after if line not in known]
            first, last = (int(moment) for moment in times.split())
            print("CHECK", "whole" if new == typed else "LOST", name, new, f"{(last - first) // len(keys)} ms a key")
            rest = iter("".join(typed))
            check(all(letter in rest for letter in "".join(new)), "nothing twice nor elsewhere, " + name, stops=False)
            # The emulator takes 0.2 s for a key by itself, ten times more than a phone.
            if pause == 0.4: check(new == typed, "nothing lost, " + name, stops=False)


def errors_elsewhere():
    """A second v puts errors under the lines above the one being typed: it stays in sight."""
    start([ENERGY])
    tap(L("add_line"))
    time.sleep(1.5)
    type_text("v = 10 m/s")
    time.sleep(2)
    shot("c70 errors under other lines")
    field, bar = find(kind="EditText"), find(L("done"))
    print("   field", field and field.bounds, "bar", bar and bar.bounds)
    check(field is not None and bar is not None and field.bounds[3] <= bar.bounds[1], "the line typed stays in sight", stops=False)
    check(keyboard_is_shown(), "with its keyboard")


def edited_formula(text):
    """The frame of the line edited in mathematical notation: the other lines take a long press."""
    return check_there(next((n for n in screen() if text in n.description and not n.long_clickable), None), "the edited formula")


# D: help, settings, languages

def help_topics():
    start([ENERGY])
    sheet_menu("help")
    appears(L("help_title"), "the help")
    shot("d01 help")
    tap(L("help_advice"), "a topic")
    time.sleep(0.6)
    shot("d02 topic")
    back()
    appears(L("help_title"), "Back returns to the index")
    tap(kind="EditText", what="the search field")
    type_text("unites")
    appears(L("help_units"), "the topic of that name comes first")
    shot("d03 search")
    type_text("zzz")
    appears(L("no_results", "uniteszzz"), "nothing found")
    shot("d04 nothing found")


def settings():
    start([ENERGY])
    sheet_menu("settings")
    time.sleep(0.6)
    shot("d10 settings")
    scroll()
    shot("d11 settings, below")
    tap_at(*check_there(scroll_to(L("send_feedback")), "the row of the feedback").center)
    time.sleep(0.6)
    shot("d12 feedback")
    back()
    scroll_to(L("send_feedback"))
    scroll()
    # The last row opens About Me.
    rows = [n for n in screen() if n.text and n.bounds[1] > size()[1] // 2]
    tap_at(*rows[-1].center)
    time.sleep(0.8)
    shot("d13 about")


def in_english():
    start(ALL, "en-US")
    shot("d20 en sheet")
    show_list()
    shot("d21 en list")
    tap("Lectures")
    time.sleep(1.5)
    shot("d22 en advice")
    tap(L("sheet_more_actions"))
    shot("d23 en menu")
    tap(L("help"))
    time.sleep(0.6)
    shot("d24 en help")


def in_spanish():
    start([READINGS], "es-ES")
    time.sleep(1)
    shot("d30 es advice")
    show_list()
    tap(L("new_from_example"))
    time.sleep(1)
    shot("d31 es examples")
    back()
    tap(L("tab_references"))
    time.sleep(1)
    shot("d32 es references")


def in_german():
    """Another language of the device: English, not French."""
    start([READINGS], "de-DE")
    time.sleep(1)
    shot("d40 de sheet")


def another_language_while_open():
    start([READINGS])
    show_list()
    shell(f"cmd locale set-app-locales {PACKAGE} --user current --locales en-US")
    time.sleep(3)
    shot("d50 the language changed")
    global language
    language = "en"
    appears(L("sheets_title"), "the list is in English")
    tap("Lectures")
    time.sleep(1.5)
    shot("d51 the sheet in the new language")


# E: dark, large text, landscape, tablet

def dark():
    shell("cmd uimode night yes")
    try:
        start([READINGS, CURVES])
        time.sleep(1)
        shot("e01 dark sheet")
        show_list()
        shot("e02 dark list")
        tap("Courbes")
        time.sleep(1)
        press(lines()[2])
        tap(L("plot_against"))
        tap("t")
        time.sleep(2)
        shot("e03 dark plot")
    finally:
        shell("cmd uimode night no")


def large_text():
    shell("settings put system font_scale 2.0")
    try:
        start(ALL)
        time.sleep(1)
        shot("e10 large sheet")
        tap_at(*lines()[1].center)
        time.sleep(3)
        check(keyboard_is_shown(), "the keyboard of a line in large text", stops=False)
        shot("e11 large keyboard bar")
        tap(L("done"))
        show_list()
        shot("e12 large list")
        tap("Lectures")
        time.sleep(1)
        shot("e13 large advice")
    finally:
        shell("settings put system font_scale 1.0")


def landscape():
    start(ALL)
    rotate(1)
    shot("e20 landscape")
    tap_at(*lines()[1].center)
    time.sleep(1.5)
    field = appears(kind="EditText", what="the field of the line")
    top, bottom = field.bounds[1], field.bounds[3]
    check(bottom - top > 100, f"the edited line keeps {bottom - top} pixels above the keyboard", stops=False)
    shot("e21 landscape, editing")
    rotate(0)
    time.sleep(2)
    field = appears(kind="EditText", what="the line is still edited once the phone turned")
    check(field.focused and keyboard_is_shown(), "the edited line keeps its caret and keyboard", stops=False)
    shot("e23 editing, turned back")
    rotate(1)
    time.sleep(2)
    tap(L("done"))
    shot("e22 landscape, done")


def tablet():
    shell("wm size 1600x2560")
    shell("wm density 280")
    time.sleep(2)
    try:
        start(ALL)
        time.sleep(1)
        shot("e30 tablet")
        rotate(1)
        shot("e31 tablet, landscape")
        tap("Lectures")
        time.sleep(1.5)
        shot("e32 another sheet")
        press(matching(screen(), "Lectures")[0])
        tap(L("delete"))
        undo(L("sheet_deleted", "Lectures"), "the notice of the deletion", "e33 the open sheet deleted")
        time.sleep(1.5)
        shot("e34 undone")
        tap(L("tab_references"))
        time.sleep(1)
        tap("Vitesse de la lumière")
        time.sleep(1)
        shot("e35 references")
    finally:
        rotate(0)
        shell("wm size reset")
        shell("wm density reset")


# Android 9 redraws a window in a way that sends an event at each blink of the caret, so nothing
# can be read there while a field has the focus: its places are known, and what it did is on disk.

def android_9():
    done, editor_done = (984, 1444), (993, 147)
    start([ENERGY])
    shot("o01 sheet")
    tap_at(*lines()[1].center)
    time.sleep(1.5)
    check(keyboard_is_shown(), "the keyboard is up")
    clear_field()
    type_text("v = 10 m/s")
    shot("o02 editing a line")
    tap_at(*done)
    saved("the edit of the line is saved", lambda s: "v = 10 m/s" in s["Énergie cinétique"])
    check(len(lines()) == 4, "the sheet is read again", stops=False)
    shot("o03 recalculated")
    sheet_menu("edit_as_text")
    time.sleep(1.5)
    key("MOVE_END")
    key("ENTER")
    type_text("x = 2 kg")
    shot("o04 text editor")
    tap_at(*editor_done)
    saved("the text is applied", lambda s: "x = 2 kg" in s["Énergie cinétique"])
    appears(L("sheet_more_actions"), "the sheet again")
    shot("o05 applied")
    show_list()
    press(appears("Énergie cinétique"))
    tap(L("delete"))
    undo(L("sheet_deleted", "Énergie cinétique"), "the notice of the deletion", "o06 deleted, with undo")
    appears("Énergie cinétique", "the sheet is back")
    saved("it is on disk", lambda s: "Énergie cinétique" in s)


def turns():
    """How often the keyboard follows a turn of the phone, and what the system says when it does not."""
    start([ENERGY])
    lost = turned("a line", lambda: tap_at(*lines()[1].center))
    start([ENERGY])
    sheet_menu("edit_as_text")
    lost += turned("the text", lambda: tap_at(*appears(kind="EditText", what="the text editor").center))
    # The title takes the keyboard as its dialog opens, and is typed over the one there.
    start([ENERGY])
    sheet_menu("rename")
    lost += turned("the title", lambda: appears(kind="EditText", what="the field of the title"), turns=4)
    check(lost == 0, f"the keyboard follows the turns, {lost} lost of 32", stops=False)
    type_text("Essai")
    tap(L("rename"))
    saved("the sheet is renamed", lambda s: any(title.endswith("Essai") for title in s))


def turned(what, begin, turns=14):
    begin()
    time.sleep(1.5)
    check(keyboard_is_shown(), f"the keyboard opens with {what}", stops=False)
    lost = 0
    for turn in range(turns):
        adb("logcat", "-c")
        rotate(1 - turn % 2)
        states = []
        for _ in range(4):
            states.append(int(keyboard_is_shown()))
            time.sleep(0.7)
        print("TURN", what, turn, states, flush=True)
        # Just booted, the emulator once answered 15 s after the app asked for the keyboard.
        late = time.time()
        while not states[-1] and time.time() - late < 25:
            time.sleep(1)
            states[-1] = int(keyboard_is_shown())
        if time.time() - late > 1: print("TURN", what, turn, f"late by {time.time() - late:.0f} s", flush=True)
        if all(states) and turn > 0: continue
        for line in adb("logcat", "-d", "-v", "time", "*:D").splitlines():
            if re.search(r"ImeTracker.*onRequest|requestedVisibleTypes|service.*onStartInput\(", line): print("   LOG", line[:200])
        if states[-1]: continue
        lost += 1
        # In landscape the list has a search field too.
        field = next((n for n in screen() if n.kind == "EditText" and n.focused), None)
        print("TURN", what, turn, "caret", field is not None)
        if field: tap_at(*field.center)
        else: begin()
        time.sleep(1.5)
        print("TURN", what, turn, "after a touch", keyboard_is_shown(), flush=True)
    rotate(0)
    return lost


GROUPS = {
    "turns": [turns],
    "a": [first_launch, delete_the_open_sheet, swipe_a_sheet, long_list, unreadable],
    "b": [references, text_editor, plots],
    "c": [ruler, corrections, add_button, empty_sheet, scanner, math_input, quick_returns, errors_elsewhere],
    "d": [help_topics, settings, in_english, in_spanish, in_german, another_language_while_open],
    "e": [dark, large_text, landscape, tablet],
    "oldest": [android_9],
}

if __name__ == "__main__":
    chosen = sys.argv[1:] or list(GROUPS)[1:-1]
    cases = [c for group in chosen for c in GROUPS[group]]
    sys.exit(run([(c.__name__, c) for c in cases]))
