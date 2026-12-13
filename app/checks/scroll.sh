#!/usr/bin/env bash
# Check: the terminal's scrollback under the pointer, through the real window with no window shown. A shell prints
# four hundred lines. It fails unless: the wheel over the terminal goes back three rows a notch with the column open
# and with it folded; the scroll bar's thumb keeps one width with round ends and shows more strongly under the pointer; a press on the thumb and a drag take the
# scrollback with it, to the very top when dragged past it; a press on the bar under the thumb goes there (the foot
# is the newest line); a letter typed in the writing box takes it back to the foot; the wheel over the writing box moves the scrollback too; and with the column open a drag of the thumb moves the scrollback and not the column's seam.
# Uses no Claude Code; the person's settings are not touched. Needs the release build and python3. Set KEEP=<folder>
# to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/scroll/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
s = facts("start")
foot = s.get("total", 0) - s.get("showing", 0)
drawn = s.get("drawn") or {}
check(s.get("total", 0) > 400 and s.get("above") == foot, f"four hundred lines leave a scrollback, showing its newest lines, got {s}")
check(drawn.get("shown") is True and drawn.get("width") == 6 and drawn.get("radius") == 3 and [drawn.get("x"), drawn.get("y"), drawn.get("height")] == [s["thumb"][0], s["thumb"][1], s["thumb"][3]],
      f"the thumb is drawn with round ends where the terminal says it is, got {drawn} for {s.get('thumb')}")
o = facts("wheel-open")
check(o.get("above") == foot - 9, f"with the column open, three notches of the wheel go back nine rows, got {o.get('above')} from {foot}")
f = facts("wheel-folded")
check(f.get("above") == o.get("above", 0) - 9, f"with the column folded the wheel goes back nine more, got {f.get('above')} from {o.get('above')}")
h = facts("hover")
hd = h.get("drawn") or {}
check(h.get("hover") is True and hd.get("width") == 6 and hd.get("radius") == 3 and hd.get("x") == h.get("thumb", [None])[0] and hd.get("strength", 0) > drawn.get("strength", 1),
      f"under the pointer the thumb keeps its width and its place and shows more strongly, got hover {h.get('hover')} drawn {hd} from {drawn}")
check(s.get("foot", 0) >= 6 and s["thumb"][1] + s["thumb"][3] <= s.get("height", 0) - s.get("foot", 0) + 0.5,
      f"the thumb ends above the writing box, which lies over the terminal's foot, got thumb {s.get('thumb')} in a view {s.get('height')} tall whose foot of {s.get('foot')} the box covers")
check(h.get("thumb", [0])[0] + h.get("thumb", [0, 0, 0])[2] <= h.get("width", 0) - 5, f"and keeps clear of the window's own edge, got thumb {h.get('thumb')} in a view {h.get('width')} wide")
t = facts("dragged-top")
check(t.get("held") is True and t.get("above") == 0, f"the thumb dragged past the top shows the oldest line, got held {t.get('held')} above {t.get('above')}")
check(facts("let-go").get("held") is False and facts("let-go").get("above") == 0, "letting go leaves the scrollback where it was dragged to")
check(facts("foot").get("above") == foot, f"a press at the bar's foot goes to the newest line, got {facts('foot').get('above')} of {foot}")
check(facts("wheel-box").get("above") == foot - 6, f"the wheel over the writing box moves the terminal's scrollback too, got {facts('wheel-box').get('above')} from {foot}")
# A key typed in the writing box takes the terminal back to its newest lines, as a key into the program does; a
# modifier alone does not.
check(facts("after-shift").get("above") == foot - 6, f"a modifier pressed alone leaves the scrollback where it was, got {facts('after-shift').get('above')} of {foot}")
check(facts("typed").get("above") == foot, f"a letter typed in the writing box takes the terminal back to its newest line, got {facts('typed').get('above')} of {foot}")
d = facts("dragged-open")
c = facts("column")
check(d.get("held") is True and 0 < d.get("above", 0) < foot, f"with the column open the thumb still drags the scrollback, got held {d.get('held')} above {d.get('above')}")
check(c.get("columnWidth") == c.get("wanted") == 559, f"and the column's seam is not moved by it, got {c.get('columnWidth')}")
log = [l for l in (work / "run.log").read_text().splitlines() if l.strip()]
check(not log, "the run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the wheel scrolls the terminal with the column open and folded, and the scroll bar's thumb keeps one width with round ends, shows more strongly under the pointer, drags the scrollback, takes a press on the bar, and is not the column's seam")
PYEOF
