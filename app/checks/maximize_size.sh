#!/usr/bin/env bash
# Check: a window made as large as the screen (maximized) can come back to the size it was. The window is never
# shown, so the desktop's part is played by the steps: the window is given a screen's size, then asked back to its
# old one. It fails unless, while large, the window's least width stays within the old window (the column grows
# with a wider window, and a least width that grew with it kept the window from coming back); and after, the
# window, the column and the terminal are as wide as before. Nothing is fetched from the network. Needs the release
# build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/full_screen/maximize_steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini" \
   QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
b, l, a = facts("before"), facts("large"), facts("after")
if not failures:
    if not (b["columnOpen"] and l["windowWidth"] == 2560): failures.append(f"the column must be open and the window made large, got open {b['columnOpen']} and {l['windowWidth']} wide")
    if l["columnWidth"] <= b["columnWidth"]: failures.append(f"a wider window gives the column the room (the terminal keeps its width), got {l['columnWidth']} from {b['columnWidth']}")
    if l["windowMinimum"] > b["windowWidth"]: failures.append(f"the window's least width must stay within the old window ({b['windowWidth']}) while large, got {l['windowMinimum']}")
    for k in ("windowWidth", "columnWidth", "termWidth"):
        if a[k] != b[k]: failures.append(f"back from large, {k} must be as before: was {b[k]}, is {a[k]}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip()]
if log: failures.append("the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a window back from being as large as the screen is the size it was, and so are its column and terminal")
PYEOF
