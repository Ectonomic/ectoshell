#!/usr/bin/env bash
# Check: a menu is as wide as its widest row needs. Menus of made-up rows are opened through the test driver. It fails unless
# a menu of short rows keeps its least width (208, or 300 with notes), a row with a shortcut beside its name (the link's
# "Open in side pane" and "Ctrl press") is whole with both, a menu asked for wider than it needs stays that wide, a
# heading and a row with a tick and a rule are shown whole, and a name far too long is cut short, in a menu that stops at
# 520 pixels. Uses no Claude Code; the person's settings are not touched. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/menu_width/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 60 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
s, k, l, m, t, a, b = (facts(n) for n in ["short", "keys", "long", "mixed", "told", "least", "least-keys"])
check(s.get("width") == 208 and not any(s.get("cut", [True])), f"short rows keep the least width of 208, got {s.get('width')}")
check(k.get("width", 0) > 208 and not any(k.get("cut", [True])), f"a row with its shortcut beside its name is whole, in a menu wider than 208, got {k.get('width')} and cut {k.get('cut')}")
check(abs(k.get("width", 0) - k.get("needed", 1e9)) < 1, f"the menu is as wide as its widest row needs and no wider, got {k.get('width')} for {k.get('needed')}")
check(l.get("width") == 520 and l["cut"][0] is True and l["cut"][1] is False, f"a name far too long is cut short in a menu that stops at 520, got {l.get('width')} cut {l.get('cut')}")
check(not any(m.get("cut", [True])) and m.get("width", 0) > 208, f"a heading, a tick and a rule are whole, got width {m.get('width')} cut {m.get('cut')}")
check(t.get("width") == 300, f"a menu with notes keeps its width of 300, got {t.get('width')}")
check(a.get("width") == 600, f"a menu asked for 600 wide stays that wide, got {a.get('width')}")
check(b.get("width", 0) >= 240 and b.get("width") == max(240, b.get("needed", 0)) or abs(b.get("width", 0) - b.get("needed", 0)) < 1, f"asked for 240 and needing more, it is as wide as it needs, got {b.get('width')} for {b.get('needed')}")
log = [x for x in (work / "run.log").read_text().splitlines() if x.strip()]
check(not log, "the run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a menu is as wide as its widest row needs, from its least width up to 520 pixels, and a name is cut short only past that")
PYEOF
