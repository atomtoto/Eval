#!/usr/bin/env python3
"""Regenerate the Android About Me content from Atom-Shared.

    python3 Scripts/sync-about-me.py            # write the generated file
    python3 Scripts/sync-about-me.py --check    # fail when it is out of date
    python3 Scripts/sync-about-me.py --source <Atom-Shared checkout>
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
PIN = REPO / "Eval.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
CACHE = REPO / ".build/atom-shared"
VIEW = "Sources/AtomShared/AboutMeView.swift"
PORTFOLIO = "Sources/AtomShared/PortfolioLink.swift"
STRINGS = "Sources/AtomShared/Resources/Localizable.xcstrings"
KOTLIN = REPO / "Android/app/src/main/kotlin/com/atom/eval/about/AboutMeContent.kt"
APP_CASE = "eval"
# Atom-Shared is written in English and translated into French; the others read it in English.
SOURCE_LANGUAGE = "en"
LANGUAGES = {"en": "english", "fr": "french"}

LITERAL = r'((?:[^"\\]|\\.)*)'
STR = r'"' + LITERAL + r'"'
SCALAR = r'([^"\\]*)'


class Failure(Exception):
    pass


@dataclass
class Catalog:
    strings: dict
    language: str


@dataclass
class Link:
    label: str
    url: str


@dataclass
class App:
    name: str
    description: str
    url: str


@dataclass
class Content:
    title: str
    greeting: str
    greeting_emoji: str | None
    introduction: str
    links_header: str
    links: list[Link]
    one_bms_header: str
    one_bms_paragraphs: list[str]
    one_bms_site_title: str | None
    one_bms_site_value: str | None
    apps_header: str
    apps: list[App]
    thanks: str
    feedback: str


def git(*args: str, cwd: Path) -> str:
    result = subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True)
    if result.returncode != 0:
        raise Failure(f"git {' '.join(args)} failed in {cwd}:\n{result.stderr.strip()}")
    return result.stdout.strip()


def package_pin() -> tuple[str, str, str]:
    if not PIN.is_file():
        raise Failure(f"{PIN} is missing; run `xcodebuild -resolvePackageDependencies` first.")
    data = json.loads(PIN.read_text(encoding="utf-8"))
    for pin in data.get("pins", []):
        if pin.get("identity") == "atom-shared":
            state = pin.get("state", {})
            revision = state.get("revision")
            version = state.get("version")
            if not revision or not version:
                raise Failure("The Atom-Shared pin in Package.resolved has no version or revision.")
            return pin["location"], revision, version
    raise Failure("Package.resolved has no atom-shared pin.")


def checkout(location: str, revision: str, version: str) -> Path:
    if not (CACHE / ".git").is_dir():
        CACHE.parent.mkdir(parents=True, exist_ok=True)
        git("clone", "--filter=blob:none", "--no-checkout", location, str(CACHE), cwd=REPO)
    try:
        head = git("rev-parse", "HEAD", cwd=CACHE)
    except Failure:
        head = ""
    if head != revision:
        try:
            git("fetch", "--depth", "1", "origin", revision, cwd=CACHE)
        except Failure:
            git("fetch", "--depth", "1", "origin", f"refs/tags/{version}", cwd=CACHE)
        git("checkout", "--force", "FETCH_HEAD", cwd=CACHE)
    if not (CACHE / VIEW).is_file():
        git("checkout", "--force", "HEAD", cwd=CACHE)
    return CACHE


def strip_comments(text: str) -> str:
    return "\n".join(line for line in text.splitlines() if not line.strip().startswith("//"))


def unescape(raw: str, where: str) -> str:
    out: list[str] = []
    index = 0
    escapes = {"n": "\n", "t": "\t", '"': '"', "\\": "\\", "'": "'", "0": "\0"}
    while index < len(raw):
        character = raw[index]
        if character == "\\" and index + 1 < len(raw):
            following = raw[index + 1]
            if following not in escapes:
                raise Failure(f"Unexpected escape \\{following} in {where}.")
            out.append(escapes[following])
            index += 2
            continue
        out.append(character)
        index += 1
    return "".join(out)


def localized(catalog: Catalog, raw: str, app_name: str, where: str) -> str:
    if raw.count(r"\(") != raw.count(r"\(app.name)"):
        raise Failure(f"{where} interpolates something other than app.name.")
    key = unescape(raw.replace(r"\(app.name)", "%@"), where)
    entry = catalog.strings.get(key)
    if entry is None:
        raise Failure(f"Atom-Shared's Localizable.xcstrings has no entry for {key!r} ({where}).")
    value = entry.get("localizations", {}).get(catalog.language, {}).get("stringUnit", {}).get("value")
    if value is None and catalog.language == SOURCE_LANGUAGE:
        value = key
    if value is None:
        raise Failure(f"Atom-Shared's Localizable.xcstrings has no {catalog.language} value for {key!r} ({where}).")
    return value.replace("%@", app_name)


def block_end(text: str, brace: int, where: str) -> int:
    depth = 0
    for index in range(brace, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return index
    raise Failure(f"Unbalanced braces in {where}.")


def guard_of(text: str, position: int) -> tuple[str, str] | None:
    guarding = None
    for match in re.finditer(r"if app (==|!=) \.(\w+)\s*\{", text):
        if match.end() > position:
            break
        closing = block_end(text, match.end() - 1, "an app condition")
        if closing > position:
            guarding = (match.group(1), match.group(2))
    return guarding


def includes(guarding: tuple[str, str] | None, case: str) -> bool:
    if guarding is None:
        return True
    operator, guarded = guarding
    return (operator == "==" and guarded == case) or (operator == "!=" and guarded != case)


@dataclass
class Section:
    header: str | None
    body: str
    start: int
    header_span: tuple[int, int] | None


def sections_of(view: str) -> list[Section]:
    starts = [match.start() for match in re.finditer(r"Section\s*[({]", view)]
    if not starts:
        raise Failure("AboutMeView.swift has no Section.")
    title = view.find("navigationTitle(")
    if title < 0:
        raise Failure("AboutMeView.swift has no navigationTitle.")
    bounds = starts + [title]
    sections = []
    for index, start in enumerate(starts):
        body = view[start : bounds[index + 1]]
        header = re.match(r'Section\(localized\("' + LITERAL + r'"\)\)', body)
        span = None
        name = None
        if header:
            name = unescape(header.group(1), "a section header")
            span = (start + header.start(), start + header.end())
        else:
            found = re.search(r'header:\s*\{\s*Text\(localized\("' + LITERAL + r'"\)\)', body)
            if found:
                name = unescape(found.group(1), "a section header")
                span = (start + found.start(), start + found.end())
        sections.append(Section(name, body, start, span))
    return sections


def parse(view: str, portfolio: str, catalog: Catalog) -> Content:
    view = strip_comments(view)
    names = {match.group(1): match.group(2) for match in re.finditer(r"case \.(\w+): " + '"' + SCALAR + '"', view)}
    if APP_CASE not in names:
        raise Failure(f"AboutMeApp no longer has a {APP_CASE} case.")
    app_name = names[APP_CASE]

    title = re.search(r'navigationTitle\(localized\("' + LITERAL + r'"\)\)', view)
    if not title:
        raise Failure("AboutMeView.swift has no navigationTitle(localized(…)).")

    sections = sections_of(view)
    covered: list[tuple[int, int]] = [s.header_span for s in sections if s.header_span]

    def section(marker: str, what: str) -> Section:
        found = [s for s in sections if re.search(marker, s.body)]
        if len(found) != 1:
            raise Failure(f"AboutMeView.swift no longer has exactly one {what} section.")
        return found[0]

    intro = section(r"Label\s*\{\s*Text\(localized\(", "intro")
    links = section(r"(?<!\w)LinkPreview\(|(?<!\w)Link\(destination:", "links")
    one_bms = section(r"LabeledContent\s*\{", "One BMS")
    apps = section(r"otherApp\(", "other apps")
    closing = section(r"NavigationLink\(destination: feedback\)", "closing")
    if len({id(s) for s in (intro, links, one_bms, apps, closing)}) != 5:
        raise Failure("AboutMeView.swift does not keep the intro, links, One BMS, apps and closing sections apart.")

    greeting = re.search(
        r'Label\s*\{\s*Text\(localized\("' + LITERAL + r'"\)\)\s*\}\s*icon:\s*\{\s*Text\("' + LITERAL + r'"\)\s*\}',
        intro.body,
    )
    if not greeting:
        raise Failure("The intro no longer greets with a Label { Text(localized(…)) } icon: { Text(…) }.")
    covered.append((intro.start + greeting.start(), intro.start + greeting.end()))
    greeting_text = localized(catalog, greeting.group(1), app_name, "the greeting")
    greeting_emoji = unescape(greeting.group(2), "the greeting emoji")

    variant = re.search(
        r"if app == \.(\w+) \{\s*Text\(localized\(\s*"
        + STR
        + r"\s*\)\)\s*\}\s*else \{\s*Text\(localized\(\s*"
        + STR
        + r"\s*\)\)",
        intro.body,
    )
    if variant:
        covered.append((intro.start + variant.start(), intro.start + variant.end()))
        chosen = variant.group(2) if variant.group(1) == APP_CASE else variant.group(3)
    else:
        plain = re.search(r"Text\(localized\(\s*" + STR + r"\s*\)\)", intro.body)
        if not plain:
            raise Failure("The intro has no Text(localized(…)).")
        covered.append((intro.start + plain.start(), intro.start + plain.end()))
        chosen = plain.group(1)
    introduction = localized(catalog, chosen, app_name, "the introduction")

    page = LANGUAGES[catalog.language]
    portfolio_url = re.search(r"static let " + page + r' = URL\(string: "([^"]+)"\)', strip_comments(portfolio))
    if not portfolio_url:
        raise Failure(f"PortfolioLink.swift has no {page} URL.")
    portfolio_title = re.search(
        r"(?<!\w)LinkPreview\(destination: PortfolioLink\.destination\(locale: locale\), title: localized\(\s*"
        + STR
        + r"\s*\)\)",
        links.body,
    )
    if not portfolio_title:
        raise Failure("The links section no longer opens the portfolio with LinkPreview(_:title:).")
    covered.append((links.start + portfolio_title.start(), links.start + portfolio_title.end()))
    external = [Link(localized(catalog, portfolio_title.group(1), app_name, "the portfolio title"), portfolio_url.group(1))]

    addresses = list(re.finditer(r'Link\(destination: URL\(string: "([^"]+)"\)!\)', links.body))
    if not addresses:
        raise Failure("The links section has no Link(destination: URL(string: …)).")
    for index, address in enumerate(addresses):
        window_start = address.end()
        window_end = addresses[index + 1].start() if index + 1 < len(addresses) else len(links.body)
        window = links.body[window_start:window_end]
        label = re.search(r'Text\("' + LITERAL + r'"\)', window) or re.search(
            r'Label\("' + LITERAL + r'", systemImage: "', window
        )
        if not label:
            raise Failure(f"The link to {address.group(1)} has no label.")
        covered.append((links.start + address.start(), links.start + window_start + label.end()))
        external.append(Link(unescape(label.group(1), "a link label"), address.group(1)))

    if not includes(guard_of(view, one_bms.start), APP_CASE):
        one_bms_paragraphs: list[str] = []
        site_title = None
        site_value = None
        covered.append((one_bms.start, one_bms.start + len(one_bms.body)))
    else:
        site = re.search(
            r"LabeledContent\s*\{\s*Text\(localized\(\s*"
            + STR
            + r"\s*\)\)\s*\}\s*label:\s*\{\s*Label\(localized\(\s*"
            + STR
            + r'\s*\), systemImage: "'
            + SCALAR
            + r'"\)\s*\}',
            one_bms.body,
        )
        if not site:
            raise Failure("The One BMS section no longer lists its website with LabeledContent.")
        covered.append((one_bms.start + site.start(), one_bms.start + site.end()))
        site_value = localized(catalog, site.group(1), app_name, "the One BMS website value")
        site_title = localized(catalog, site.group(2), app_name, "the One BMS website title")
        paragraphs = [
            paragraph
            for paragraph in re.finditer(r"Text\(localized\(\s*" + STR + r"\s*\)\)", one_bms.body)
            if not (site.start() <= paragraph.start() < site.end())
        ]
        if not paragraphs:
            raise Failure("The One BMS section has no Text(localized(…)).")
        for paragraph in paragraphs:
            covered.append((one_bms.start + paragraph.start(), one_bms.start + paragraph.end()))
        one_bms_paragraphs = [localized(catalog, p.group(1), app_name, "a One BMS paragraph") for p in paragraphs]

    apps_header = apps.header
    if apps_header is None:
        raise Failure("The other apps section has no header.")
    other_apps: list[App] = []
    for call in re.finditer(
        r'otherApp\(\s*"' + LITERAL + r'",\s*description: "' + LITERAL + r'",\s*destination: (URL\(string: "([^"]+)"\)!|nil),\s*icon: "'
        + SCALAR
        + r'"',
        apps.body,
    ):
        covered.append((apps.start + call.start(), apps.start + call.end()))
        if call.group(3) == "nil":
            raise Failure(f"{call.group(1)} has no destination in AboutMeView.swift; give it one or teach the port about linkless apps.")
        if not includes(guard_of(apps.body, call.start()), APP_CASE):
            continue
        other_apps.append(
            App(
                unescape(call.group(1), "an app name"),
                localized(catalog, call.group(2), app_name, "an app description"),
                call.group(4),
            )
        )
    if not other_apps:
        raise Failure("The other apps section shows no app for Eval.")

    thanks = re.search(r"Text\(localized\(\s*" + STR + r"\s*\)\)", closing.body)
    if not thanks:
        raise Failure("The closing section has no Text(localized(…)).")
    covered.append((closing.start + thanks.start(), closing.start + thanks.end()))
    feedback = re.search(
        r"NavigationLink\(destination: feedback\)\s*\{\s*Label\(localized\(\s*" + STR + r'\s*\), systemImage: "',
        closing.body,
    )
    if not feedback:
        raise Failure("The closing section no longer links to the feedback form with NavigationLink(destination: feedback).")
    covered.append((closing.start + feedback.start(), closing.start + feedback.end()))

    body_start = sections[0].start
    body_end = sections[-1].start + len(sections[-1].body)
    body = view[body_start:body_end]
    covered = [(start - body_start, end - body_start) for start, end in covered]
    for pattern, what in (
        (r"localized\(", "localized(…)"),
        (r"otherApp\(", "otherApp(…)"),
        (r"Link\(destination:", "Link(destination:)"),
        (r"LabeledContent\s*\{", "LabeledContent"),
    ):
        for marker in re.finditer(pattern, body):
            if not any(start <= marker.start() < end for start, end in covered):
                line = body.count("\n", 0, marker.start()) + 1
                raise Failure(
                    f"AboutMeView.swift line {line} in the About Me body has a {what} the port does not understand; "
                    "update Scripts/sync-about-me.py and the Android screen."
                )

    return Content(
        title=localized(catalog, title.group(1), app_name, "the title"),
        greeting=greeting_text,
        greeting_emoji=greeting_emoji or None,
        introduction=introduction,
        links_header=localized(catalog, links.header or "", app_name, "the links header"),
        links=external,
        one_bms_header=localized(catalog, one_bms.header or "", app_name, "the One BMS header"),
        one_bms_paragraphs=one_bms_paragraphs,
        one_bms_site_title=site_title,
        one_bms_site_value=site_value,
        apps_header=localized(catalog, apps_header, app_name, "the apps header"),
        apps=other_apps,
        thanks=localized(catalog, thanks.group(1), app_name, "the closing thanks"),
        feedback=localized(catalog, feedback.group(1), app_name, "the feedback label"),
    )


def kotlin(value: str) -> str:
    escaped = value.replace("\\", "\\\\").replace('"', '\\"').replace("$", "\\$").replace("\n", "\\n")
    return f'"{escaped}"'


def kotlin_value(content: Content) -> list[str]:
    def text(value: str | None) -> str:
        return kotlin(value) if value else "null"

    def items(name: str, entries: list[str]) -> list[str]:
        if not entries:
            return [f"        {name} = listOf(),"]
        return [f"        {name} = listOf(", *[f"            {entry}," for entry in entries], "        ),"]

    return [
        f"        title = {text(content.title)},",
        f"        greeting = {text(content.greeting)},",
        f"        greetingEmoji = {text(content.greeting_emoji)},",
        f"        introduction = {text(content.introduction)},",
        f"        linksHeader = {text(content.links_header)},",
        *items("links", [f"AboutMeLink({kotlin(link.label)}, {kotlin(link.url)})" for link in content.links]),
        f"        oneBmsHeader = {text(content.one_bms_header)},",
        *items("oneBmsParagraphs", [kotlin(paragraph) for paragraph in content.one_bms_paragraphs]),
        f"        oneBmsSiteTitle = {text(content.one_bms_site_title)},",
        f"        oneBmsSiteValue = {text(content.one_bms_site_value)},",
        f"        appsHeader = {text(content.apps_header)},",
        *items("apps", [
            f"AboutMeAppLink({kotlin(app.name)}, {kotlin(app.description)}, {kotlin(app.url)})" for app in content.apps
        ]),
        f"        thanks = {text(content.thanks)},",
        f"        feedback = {text(content.feedback)},",
    ]


def kotlin_file(contents: dict[str, Content], version: str) -> str:
    lines = [
        f"// Generated from Atom-Shared {version} by Scripts/sync-about-me.py. Do not edit.",
        "",
        "package com.atom.eval.about",
        "",
        "internal data class AboutMeLink(val label: String, val url: String)",
        "",
        "internal data class AboutMeAppLink(val name: String, val description: String, val url: String)",
        "",
        "internal data class AboutMeContent(",
        "    val title: String,",
        "    val greeting: String,",
        "    val greetingEmoji: String?,",
        "    val introduction: String,",
        "    val linksHeader: String,",
        "    val links: List<AboutMeLink>,",
        "    val oneBmsHeader: String,",
        "    val oneBmsParagraphs: List<String>,",
        "    val oneBmsSiteTitle: String?,",
        "    val oneBmsSiteValue: String?,",
        "    val appsHeader: String,",
        "    val apps: List<AboutMeAppLink>,",
        "    val thanks: String,",
        "    val feedback: String,",
        ")",
        "",
        "/** The page in a language of the app; Atom-Shared has it in English and in French. */",
        "internal fun aboutMeContent(language: String): AboutMeContent =",
        '    if (language == "fr") french else english',
    ]
    for language, content in contents.items():
        lines += ["", f"private val {LANGUAGES[language]} by lazy {{", "    AboutMeContent(", *kotlin_value(content), "    )", "}"]
    return "\n".join(lines + [""])


def main() -> int:
    parser = argparse.ArgumentParser(description="Regenerate the Android About Me content from Atom-Shared.")
    parser.add_argument("--check", action="store_true", help="fail when the generated file is out of date")
    parser.add_argument("--source", type=Path, help="an Atom-Shared checkout to read instead of the pinned revision")
    arguments = parser.parse_args()

    try:
        location, revision, version = package_pin()
        source = arguments.source.resolve() if arguments.source else checkout(location, revision, version)
        view = source / VIEW
        portfolio = source / PORTFOLIO
        strings = source / STRINGS
        for needed in (view, portfolio, strings):
            if not needed.is_file():
                raise Failure(f"{needed} is missing.")
        entries = json.loads(strings.read_text(encoding="utf-8")).get("strings", {})
        page, addresses = view.read_text(encoding="utf-8"), portfolio.read_text(encoding="utf-8")
        contents = {language: parse(page, addresses, Catalog(entries, language)) for language in LANGUAGES}
        generated = {KOTLIN: kotlin_file(contents, version)}
    except Failure as failure:
        print(f"sync-about-me: {failure}", file=sys.stderr)
        return 1

    stale = [path for path, text in generated.items() if not path.is_file() or path.read_text(encoding="utf-8") != text]
    if arguments.check:
        if stale:
            for path in stale:
                print(f"sync-about-me: {path.relative_to(REPO)} is out of date", file=sys.stderr)
            print("sync-about-me: run `python3 Scripts/sync-about-me.py` and commit the result.", file=sys.stderr)
            return 1
        print(f"sync-about-me: Android matches Atom-Shared {version}")
        return 0

    for path, text in generated.items():
        path.write_text(text, encoding="utf-8", newline="\n")
        print(f"sync-about-me: wrote {path.relative_to(REPO)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
