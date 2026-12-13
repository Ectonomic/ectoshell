#!/usr/bin/env bash
# Check: a page going full screen leaves the shell's window alone. Full screen is a window of its own at the size of the
# screen the shell's window is on, so the shell's window, its column and its terminal keep the width they had the whole
# time (a full screen that made the shell's window larger grew the column with it, and with it the least width the
# window would go back to), and its least width stays what it was. No window is shown. The page is a file; nothing is
# fetched from the network. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/full_screen/size_steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini" QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND"' ECTO_BROWSER="file://$here/full_screen/page.html" \
   QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
b, f, a, ff = facts("before"), facts("full"), facts("after"), facts("full-facts")
if not failures:
    if ff.get("fullPanel") != "browser": failures.append(f"the page must be full, got {ff.get('fullPanel')!r}")
    screen, full = (ff.get("full") or {}).get("screen"), ff.get("full") or {}
    if not screen or full.get("size") != screen: failures.append(f"the full screen window must take the screen's size, got {full.get('size')} on a screen of {screen}")
    if ff.get("window") != [1440, 900]: failures.append(f"the shell's window must stay the size it was while full, got {ff.get('window')}")
    for k in ("windowWidth", "columnWidth", "wanted", "termWidth", "windowMinimum"):
        if f[k] != b[k]: failures.append(f"while the page is full, {k} must be as before: was {b[k]}, is {f[k]}")
        if a[k] != b[k]: failures.append(f"after full screen {k} must be as before: was {b[k]}, is {a[k]}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
if log: failures.append("the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a page going full screen leaves the shell's window, its column and its terminal as they were, and the full screen window is the screen's size")
PYEOF
