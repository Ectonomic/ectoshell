#!/usr/bin/env bash
# Check: the settings. They open in a window of their own, in the app's own frame and title bar (frameless, with the
# bar's name, close button and drag, and edges that resize), which they fill under the bar, and scroll when that window
# is too short to hold them. PC resources show at the rail's foot and session limits in the column's Usage panel until
# switched off, each reading in them can be left out, the choices are kept for the next time the app opens, and with the limits
# switched off nothing is started to read them. The five-hour limit, which not every account has, shows when
# Claude Code's usage text or a session's status line reports it, and is offered in the settings either way. The
# limits come from a stand-in for Claude Code that counts its own runs, and a stand-in status line run in the app's
# own terminal; the settings are kept in a file of the check's own, never the person's. Shows no window and uses no Claude
# Code. The bar's close button and the desktop closing the window each tell the settings window once, and closing the main
# window with the settings open closes the settings and ends the app by itself. Needs the release build and python3. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
run() {
  local rc=0
  sed "s|OUT|$work|g; s|STATUS|$here/settings/status.py|g" "$here/settings/$1.json" > "$work/$1.steps.json"
  (cd "$work" && LIMITS_LOG="$work/$1.runs" LIMITS_NO_SESSION="${3:-}" ECTO_LIMITS_PROGRAM="$here/settings/limits" ECTO_SETTINGS_FILE="$work/${2:-settings}.ini" \
     QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/$1.steps.json" timeout 90 "$app" > "$work/$1.log" 2>&1) || rc=$?
  echo "$rc" > "$work/$1.status"
}
run first
cp "$work/settings.ini" "$work/kept.ini" 2>/dev/null || true
run second
run third
run five five-settings 1
run close close-settings
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def runs(name):
    path = work / f"{name}.runs"
    return path.read_text().splitlines() if path.exists() else []
unopened = facts("unopened")
check(unopened.get("usageTab") is False and unopened.get("readings") == [], f"the app starts with no Usage tab and no limits read, got tab {unopened.get('usageTab')} readings {unopened.get('readings')}")
s = facts("start")
machine = ["CPU", "GPU", "RAM", "VRAM"] if s.get("hasCard") else ["CPU", "RAM"]
check(s.get("strips") == {"resources": machine, "limits": ["5 hour", "Week", "Fable"]}, f"before anything is set, every reading shows, got {s.get('strips')}")
check(s.get("limitNames") == ["5 hour", "Week", "Fable"], f"the settings offer the limits Claude Code reports, by its names, got {s.get('limitNames')}")
o = facts("open")
check(o.get("open") is True, "the gear opens the settings")
sheet, window = o.get("sheet") or [0, 0, 0, 0], o.get("window") or [0, 0]
check(o.get("ownWindow") is True and o.get("title") == "Ectoshell Settings" and window[0] >= 400,
      f"the settings are a window of their own, named for the app, got own window {o.get('ownWindow')} titled {o.get('title')!r} of {window}")
d = o.get("dress") or {}
tokens = d.get("tokens") or {}
BAR = tokens.get("barHeight")  # the app's bar (Theme.barHeight), which the settings' window wears in place of the desktop's own
check(isinstance(BAR, int) and BAR > 0 and tokens.get("barGround", "").startswith("#") and isinstance(tokens.get("controlWidth"), int), f"the window says the bar's height, ground and button width it was made with, got {tokens}")
check(sheet == [0, 0, window[0], window[1] - BAR], f"the settings fill their window under the bar, got {sheet} in a window of {window}")
check(o.get("scrolls") is False, f"in a window as tall as they are, everything shows without scrolling, got {o.get('inside')} in {o.get('room')}")
short = facts("short")
ssheet, swindow = short.get("sheet") or [0, 0, 0, 0], short.get("window") or [0, 0]
check(short.get("scrolls") is True and swindow == [520, 260] and ssheet == [0, 0, 520, 260 - BAR],
      f"in a window made too short to hold them, the settings fill it and scroll, got {ssheet} in a window of {swindow}, scrolls: {short.get('scrolls')}")
# The window's dress: the app's own bar and frame, in place of the desktop's.
bar = d.get("bar") or {}
check(d.get("frameless") is True and d.get("clear") == "#00000000", f"the settings window is frameless and clear (its frame draws the corners), got {d.get('frameless')} {d.get('clear')}")
check(bar.get("title") == "Ectoshell Settings" and bar.get("buttons") == ["close"] and bar.get("height") == BAR and bar.get("color") == tokens.get("barGround"),
      f"the settings window wears the app's bar: the window's name, a close button, the bar's height and its dark ground, got {bar}")
check(bar.get("close") == [window[0] - tokens.get("controlWidth", 0) / 2, BAR / 2], f"the close button is at the bar's right end, got {bar.get('close')} in a window of {window}")
check(d.get("rounded") is True and (d.get("edges") or {}).get("count") == 8 and d.get("body") == [window[0], window[1] - BAR],
      f"the settings window has rounded corners, eight edges and corners that resize, and the room under the bar, got {d}")
dress, before = facts("dress"), facts("dress-before")
sw, mn = dress.get("settings") or {}, dress.get("main") or {}
TOP, LEFT, RIGHT, BOTTOM = 1, 2, 4, 8  # Qt's Edge flags
check((before.get("settings") or {}).get("edges", {}).get("started") == 0 and (before.get("main") or {}).get("bar", {}).get("moves") == 0, "no edge was pressed and no bar dragged before the check does")
check(sw.get("edges", {}).get("started") == 3 and sw.get("edges", {}).get("lastEdge") == (TOP | LEFT),
      f"presses on the settings window's left edge, bottom right corner and top left corner each ask the desktop to resize it (the last the top left), got {sw.get('edges')}")
check(sw.get("bar", {}).get("moves") == 1, f"a drag of the settings window's bar asks the desktop to move the window once, got {sw.get('bar', {}).get('moves')}")
check(mn.get("frameless") is True and mn.get("rounded") is True and mn.get("edges", {}).get("started") == 1 and mn.get("edges", {}).get("lastEdge") == LEFT,
      f"the main window's left edge asks the desktop to resize it, as the settings window's do, got {mn.get('edges')}")
check(mn.get("bar", {}).get("moves") == 1 and (mn.get("bar") or {}).get("title") == "Ectoshell" and (mn.get("bar") or {}).get("buttons") == ["minimize", "maximize", "close"] and mn.get("bar", {}).get("color") == bar.get("color") and mn.get("bar", {}).get("height") == bar.get("height"),
      f"the main window's bar is the same part: the same height and ground, its own three buttons, and a drag asks the desktop to move the window, got {mn.get('bar')}")
st = facts("stranger")
check(st.get("frameless") is True and (st.get("bar") or {}).get("title") == "Made up window" and (st.get("bar") or {}).get("buttons") == ["minimize", "close"]
      and (st.get("bar") or {}).get("height") == BAR and (st.get("edges") or {}).get("count") == 8 and st.get("rounded") is True,
      f"a window the app never had wears the same frame and bar by being an AppWindow, got {st}")
check(facts("reopened").get("open") is True and facts("closed-by-bar").get("open") is False, "a press on the bar's close button closes the settings window")
# The window is told once each time it is closed: by the bar's close button, and by the desktop closing it.
check((facts("dress-bar-closed").get("settings") or {}).get("dismissals") == 1, f"a press on the bar's close button tells the settings window it was closed once, got {(facts('dress-bar-closed').get('settings') or {}).get('dismissals')}")
check(facts("closed-by-desktop").get("open") is False and (facts("dress-desktop-closed").get("settings") or {}).get("dismissals") == 2,
      f"the desktop closing the settings window tells it once more and closes it, got open {facts('closed-by-desktop').get('open')} and {(facts('dress-desktop-closed').get('settings') or {}).get('dismissals')} in all")
# The main window closing ends the app: the settings window goes with it and the app quits by itself.
check(facts("open-at-close").get("open") is True, "the settings are open when the main window is closed")
mc = facts("main-closed")
check(mc.get("settingsWanted") is False and mc.get("settingsShown") is False and mc.get("fullWanted") is False, f"closing the main window closes the settings window and any full screen window, got {mc}")
check((work / "close.status").read_text().strip() == "0", f"closing the main window ends the app by itself (no step after the close and no kill), got exit status {(work / 'close.status').read_text().strip()}")
some = facts("some")
check(some.get("strips") == {"resources": machine[1:], "limits": ["5 hour", "Week"]}, f"a reading left out is gone and the rest stay, got {some.get('strips')}")
check(some.get("limitNames") == ["5 hour", "Week", "Fable"], "a limit left out is still offered in the settings")
off = facts("off")
check(off.get("strips") == {"resources": [], "limits": []}, f"switched off, neither shows, got {off.get('strips')}")
check(s.get("usageTab") is True and some.get("usageTab") is True and off.get("usageTab") is False, f"the Usage panel's tab is there while the limits show and gone once they are switched off, got {s.get('usageTab')} {some.get('usageTab')} {off.get('usageTab')}")
check(facts("closed").get("open") is False, "the settings close")
first = runs("first")
check(len(first) == 1 and first[0] == "-p --no-session-persistence /usage", f"once a Usage panel is open the limits are read once, as Claude Code's own /usage, got {first}")
kept = (work / "kept.ini").read_text() if (work / "kept.ini").exists() else ""
check("cpu=false" in kept and "limits=false" in kept and "limitsEvery=15" in kept and "Fable" in kept, f"the choices are written to the settings file, got {kept!r}")
again = facts("again")
check((again.get("resources"), again.get("cpu"), again.get("limits"), again.get("limitsEvery"), again.get("limitsHidden")) == (False, False, False, 15, ["Fable"]),
      f"the next time the app opens, the choices are as they were left, got {again}")
check(runs("second") == [], f"a whole run with the limits switched off starts nothing to read them, got {runs('second')}")
back = facts("back")
check(len(runs("third")) == 1, f"switching the limits back on reads them once, got {len(runs('third'))} runs")
check(back.get("strips", {}).get("limits") == ["5 hour", "Week"], f"switched back on, the limits show again without the one left out, got {back.get('strips')}")
# The five-hour limit, on an account whose usage text has none.
none = facts("five-before")
check(none.get("readings") == [["Week", 20], ["Fable", 32]], f"an account without a five-hour limit shows none, got {none.get('readings')}")
check(none.get("limitNames") == ["5 hour", "Week", "Fable"] and none.get("fiveHourReported") is False, f"the settings offer the five-hour limit though Claude Code reports none, and say so, got {none.get('limitNames')} reported {none.get('fiveHourReported')}")
shown = facts("five-shown")
check(shown.get("readings") == [["5 hour", 63], ["Week", 20], ["Fable", 32]], f"a session's status line with a five-hour window puts it first, got {shown.get('readings')}")
check(shown.get("limitNames") == ["5 hour", "Week", "Fable"] and shown.get("fiveHourReported") is True, f"once reported it is offered once, as reported, got {shown.get('limitNames')}")
check((facts("five-short").get("readings") or [[None]])[0] == ["5 hour", 70], f"the newest status line stands, got {facts('five-short').get('readings')}")
check(facts("five-expired").get("readings") == [["Week", 20], ["Fable", 32]], f"a window past its reset goes by itself, got {facts('five-expired').get('readings')}")
check((facts("five-again").get("readings") or [[None]])[0] == ["5 hour", 63], f"the window after it shows again, got {facts('five-again').get('readings')}")
check(facts("five-dropped").get("readings") == [["Week", 20], ["Fable", 32]], f"a status line that carries the week alone takes the five-hour limit away, got {facts('five-dropped').get('readings')}")
for name in ("first", "second", "third", "five", "close"):
    log = [l for l in (work / f"{name}.log").read_text().splitlines() if l.strip()]
    check(not log, f"the {name} run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the settings are a window of their own in the app's own frame and bar, PC resources and session limits show until switched off, each reading can be left out, the choices are kept for the next start, limits switched off start nothing to read them, and the five-hour limit shows from the usage text or a session's status line, newest first, until its window runs out")
PYEOF
