#!/usr/bin/env bash
# Check: the title bar's search never stands on the session's name. In a window that is never shown, sized as a person
# would drag it: wide, the search is a box in the middle of the bar, with the rail open and with the rail folded (when the
# session's name stands in the bar), and the name ends before the box begins. Narrow with the rail folded, the search is
# a glyph beside the column's button, the box is gone and the name ends before the glyph. Narrow with the rail open (no
# name in the bar) the box is kept while it still reads, and narrower still it is the glyph. A real pointer press on
# the glyph opens the search. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home" "$work/folder"
sed "s|OUT|$work|g" "$here/title_search/steps.json" > "$work/steps.json"
(cd "$work/folder" && HOME="$work/home" LC_ALL=C.UTF-8 ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def f(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def bar(name):
    s = f(name).get("main", {}).get("search")
    if s is None: failures.append(f"{name}: the bar says nothing of its search"); return {}
    return s
def one_form(name, s):
    check(s.get("box") != s.get("glyph"), f"{name}: the search is the box or the glyph, never both or neither, got box {s.get('box')} glyph {s.get('glyph')}")
def clear(name, s):
    # Whatever form the search has stands clear of the fold button, the name and the column's button.
    lo, hi = s.get("boxAt" if s.get("box") else "glyphAt", [0, 0])
    left = s.get("nameAt", [0, 0])[1] if s.get("named") else s.get("foldEnd", 0)
    check(lo >= left, f"{name}: the search begins at {lo}, after what stands left of it ends at {left}")
    check(hi <= s.get("columnAt", 0), f"{name}: the search ends at {hi}, before the column's button at {s.get('columnAt')}")
for name, named, box in (("wide-open", False, True), ("wide-folded", True, True), ("narrow-folded", True, False), ("narrow-open", False, True), ("narrower-open", False, False)):
    s = bar(name)
    one_form(name, s); clear(name, s)
    check(s.get("named") is named, f"{name}: the session's name {'stands' if named else 'does not stand'} in the bar, got {s.get('named')}")
    check(s.get("box") is box, f"{name} ({s.get('width')} wide): the search is {'a box' if box else 'a glyph'}, got box {s.get('box')}")
    if box:
        lo, hi = s.get("boxAt", [0, 0])
        check(hi - lo >= 280 and abs((lo + hi) / 2 - s.get("width", 0) / 2) <= 1, f"{name}: the box is wide enough to read and in the middle of the bar, got {lo}..{hi} of {s.get('width')}")
check(bar("wide-folded").get("nameShown") == bar("wide-folded").get("nameWhole"), "wide, folded: the session's name shows whole")
check(bar("narrow-folded").get("nameShown", 0) >= 40, f"narrow, folded: some of the session's name still shows, got {bar('narrow-folded').get('nameShown')}")
check(f("before").get("shown") is False and f("pressed").get("shown") is True, f"a real press on the glyph opens the search, got {f('before').get('shown')} then {f('pressed').get('shown')}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip()]
check(not log, "the run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the title bar's search is a box while the bar has room and a glyph beside the column's button when it has not, never on the session's name, and a press on the glyph opens the search")
PYEOF
