#!/usr/bin/env python3
"""Checks that every language in Languages/ has all of Perch's text.

Usage: check-translations.py [folder of .stringsdata files from the Swift compiler]
Without the folder, only text outside SwiftUI views is checked against the source.
"""
import json
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parent.parent
literal = r'"((?:[^"\\]|\\.)*)"'
# Text that reaches the screen through a variable, so the compiler cannot see it.
keys = {
    "Ask", "Translate", "Left", "Right", "Case", "English", "Spanish", "French", "German", "Italian", "Portuguese",
    "Dutch", "Polish", "Japanese", "Korean", "Chinese",
}
for file in root.glob("Sources/**/*.swift"):
    code = file.read_text()
    if file.name == "Snapshots.swift":
        continue
    keys |= set(re.findall(r"localized\(" + literal, code))
    for body in re.findall(r"private var englishTitle: String \{(.*?)\n    \}", code, re.S):
        keys |= set(re.findall(r": " + literal, body))
    for body in re.findall(r"func englishCondition(.*?)\n    \}", code, re.S):
        keys |= set(re.findall(r"\(" + literal + ",", body))
if len(sys.argv) > 1:
    found = 0
    for file in pathlib.Path(sys.argv[1]).rglob("*.stringsdata"):
        if file.name == "Snapshots.stringsdata":
            continue
        for entries in json.loads(file.read_text()).get("tables", {}).values():
            found += len(entries)
            keys |= {entry["key"] for entry in entries}
    if not found:
        sys.exit("The compiler gave no text to check")
# Only symbols and arguments, or names that stay the same everywhere.
keys = {key for key in keys if re.search(r"[A-Za-z]", re.sub(r"%(\d+\$)?(@|lld)", "", key))}

specifier = re.compile(r"%(?:\d+\$)?(@|lld)")
problems = []
languages = [file for file in sorted(root.glob("Languages/*.lproj/Localizable.strings")) if file.parent.stem != "en"]
for file in languages:
    entries = re.findall(r"^" + literal + r"\s*=\s*" + literal + r";$", file.read_text(), re.M)
    # The compiler reports real line breaks and quotes, and the file has them escaped.
    plain = lambda text: text.replace("\\n", "\n").replace('\\"', '"')
    table = {plain(key): plain(value) for key, value in entries}
    name = file.parent.stem
    problems += [f"{name}: missing {key!r}" for key in sorted(keys - set(table))]
    for key, value in table.items():
        if sorted(specifier.findall(key)) != sorted(specifier.findall(value)):
            problems.append(f"{name}: arguments differ in {key!r}")
if not languages:
    print("\n".join(json.dumps(key, ensure_ascii=False) for key in sorted(keys)))
print("\n".join(problems))
print(f"{len(keys)} texts, {len(problems)} problems")
sys.exit(1 if problems else 0)
