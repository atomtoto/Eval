"""Lists the texts of the exported localizations that have no translation, and the stale ones.

Usage: missing_translations.py <folder of the export> <Localizable.xcstrings>
"""
import glob
import json
import re
import sys
import xml.etree.ElementTree as ET

NS = {"x": "urn:oasis:names:tc:xliff:document:1.2"}
folder, catalog = sys.argv[1:]
used = set()
for path in sorted(glob.glob(folder + "/**/*.xliff", recursive=True)):
    root = ET.parse(path).getroot()
    for file in root.findall("x:file", NS):
        name = file.get("original")
        language = file.get("target-language")
        for unit in file.iter("{%s}trans-unit" % NS["x"]):
            key = unit.get("id")
            if name.endswith("EvalApp/Localizable.xcstrings"):
                used.add(key.split("|==|")[0])
            source = unit.findtext("x:source", namespaces=NS) or ""
            target = unit.find("x:target", NS)
            if (target is None or not (target.text or "").strip()) and sum(c.isalpha() for c in re.sub("%[0-9$]*(lld|@)", "", source)) > 1:
                print("MISSING\t%s\t%s\t%s" % (language, name, json.dumps(key, ensure_ascii=False)))
keys = json.load(open(catalog, encoding="utf-8"))["strings"]
for key, entry in keys.items():
    if entry.get("extractionState") == "stale" or (used and key not in used):
        print("STALE\t%s" % json.dumps(key, ensure_ascii=False))
print("checked", len(used), "keys")
