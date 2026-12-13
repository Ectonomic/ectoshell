#!/usr/bin/env bash
# The window's words name what each line is about. No line the window or the installer shows a person uses "it",
# "its", "them", "they" or "their" in place of the noun, or the code's own names for parts of the window ("the rail",
# "the column"). This reads every string in every QML file of the window (comments left out; the test driver is not
# part of the window) and every message the installer prints. The files are found by listing the folder, so a new
# file is read without being added here.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
python3 -I - "$here/../ectoshell/qml" "$here/../../tools/install.sh" <<'PY'
import os, re, sys
qml, installer = sys.argv[1], sys.argv[2]
words = re.compile(r"\b(it|its|it's|them|they|their)\b", re.I)
parts = re.compile(r"\bthe (rail|column)\b", re.I)
string = re.compile(r'"((?:[^"\\]|\\.)*)"')
bad = []
def read(path, lines):
    for n, line in enumerate(lines, 1):
        if line.lstrip().startswith(("//", "#", "*", "/*")):
            continue
        last = line.rfind('"')
        tail = line[last + 1:]
        code = line[:last + 1 + tail.index("//")] if "//" in tail else line
        for found in string.findall(code):
            if " " in found and (words.search(found) or parts.search(found)):
                bad.append(f"{os.path.relpath(path)}:{n}: {found[:150]}")
files = sorted(f for f in os.listdir(qml) if f.endswith(".qml") and f != "TestDriver.qml")
if len(files) < 20:
    sys.exit(f"FAILED: only {len(files)} QML files were found in {qml}")
for f in files:
    read(os.path.join(qml, f), open(os.path.join(qml, f), encoding="utf-8").read().split("\n"))
read(installer, [l for l in open(installer, encoding="utf-8").read().split("\n") if "echo" in l])
if bad:
    print("FAILED: these lines point at a part without naming the part:")
    print("\n".join(bad))
    sys.exit(1)
print(f"ok: no line in the window's {len(files)} QML files or the installer's messages uses a pronoun or the code's own name in place of the part's name")
PY
