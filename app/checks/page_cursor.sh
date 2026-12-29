#!/usr/bin/env bash
# Check: over a page in the Browser panel the pointer has the shape the page asks for, as the window gives it to the desktop. Run
# on a desktop of the check's own (kwin_wayland --virtual, in a session bus of its own), with the window shown there, so the page
# is in the window's own scene as it is for the person; KWin's own pointer is moved over it (file page_cursor/pointer.py). The
# page (page_cursor/page.html, a file) has sixteen areas: a link, text, and CSS `cursor:` pointer, grab, none, ew-resize,
# nwse-resize, col-resize, a picture of the page's own (url(...)), crosshair, move, not-allowed, wait, help, default and progress.
# It fails unless the window's pointer over each is Qt's shape for it (a picture for url(...)), in the first tab and in a second
# one the link opens; it is the arrow again in the shells' list beside the page; the seam at the column's edge keeps its own
# east-west arrows, the panel's pointer button its hand, and the page the cross while the person points at it for Claude.
# Last, in the second tab, the wheel alone still scrolls the page and Ctrl with the wheel zooms it. PANEL_MODE=offscreen runs it with the page in the panel's own hidden scene (page_cursor_offscreen.sh), where
# the panel wears the page's pointer itself. "not run" where kwin_wayland, dbus-run-session, libei or python's dbus module is
# missing. Needs the release build and python3. Set KEEP=<folder> to keep what the check saw.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
if ! command -v kwin_wayland > /dev/null || ! command -v dbus-run-session > /dev/null \
   || ! python3 -I -c 'import ctypes, dbus; ctypes.CDLL("libei.so.1")' 2> /dev/null; then
  echo "ok: not run (kwin_wayland, dbus-run-session, libei and python's dbus module are needed for a real pointer)"; exit 0
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
cleanup() {
  [ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.json "$work"/*.log "$KEEP"/ 2>/dev/null; } || true
  rm -rf "$work"
}
trap cleanup EXIT
mkdir -p "$work/home" "$work/kwin-config"
mode=""
[ -n "${PANEL_MODE:-}" ] && mode="{\"panelMode\": \"$PANEL_MODE\", \"wait\": 1500},"
sed "s|\"MODE\",|$mode|; s|OUT|$work|g" "$here/page_cursor/steps.json" > "$work/steps.json"
socket="ectoshell-check-$$"
cat > "$work/run.sh" <<RUN
XDG_CONFIG_HOME="$work/kwin-config" KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 kwin_wayland --virtual --width 1600 --height 1000 --socket $socket --no-lockscreen > "$work/kwin.log" 2>&1 &
compositor=\$!
python3 -I -c 'import os, sys, time
path = os.path.join(os.environ["XDG_RUNTIME_DIR"], sys.argv[1])
for _ in range(100):
    if os.path.exists(path): break
    time.sleep(0.1)
time.sleep(1)' $socket
export WAYLAND_DISPLAY=$socket QT_QPA_PLATFORM=wayland DISPLAY= QT_FORCE_STDERR_LOGGING=1
(cd "$work" && HOME="$work/home" HISTFILE= ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini" \
   QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND"' ECTO_BROWSER="file://$here/page_cursor/page.html" \
   ECTO_SCRIPT="$work/steps.json" timeout 150 "$app" > "$work/app.log" 2>&1) &
shown=\$!
timeout 140 python3 -I "$here/page_cursor/pointer.py" "$work" > "$work/pointer.log" 2>&1 || true
wait \$shown || true
kill \$compositor; wait \$compositor 2>/dev/null || true  # (KWin writes its settings as it ends: the folder goes after.)
RUN
dbus-run-session -- bash "$work/run.sh" > "$work/session.log" 2>&1 || true
python3 -I - "$work" "$here/page_cursor/cells.json" "${PANEL_MODE:-}" <<'PYEOF'
import json, pathlib, sys
work, cells, mode = pathlib.Path(sys.argv[1]), json.load(open(sys.argv[2])), sys.argv[3]
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
# Qt's shapes for what the page asks for (Qt WebEngine's own reading of the browser's pointers).
want = {"link": 13, "text": 4, "pointer": 13, "grab": 17, "none": 10, "ew-resize": 6, "nwse-resize": 8, "col-resize": 12, "picture": 24,
        "crosshair": 2, "move": 9, "not-allowed": 14, "wait": 3, "help": 15, "default": 0, "progress": 16}
names = {0: "an arrow", 2: "a cross", 3: "a wait", 4: "a text bar", 6: "east-west arrows", 8: "diagonal arrows", 9: "four arrows", 10: "none",
         12: "a column split", 13: "a hand", 14: "a no-entry sign", 15: "a help arrow", 16: "a busy arrow", 17: "an open hand", 24: "the page's picture"}
ready = facts("ready-1")
check(ready.get("offscreen") is (mode == "offscreen"), f"the page is drawn {'in the panel scene' if mode == 'offscreen' else 'in the window scene'}, got offscreen {ready.get('offscreen')}")
for tab in (1, 2):
    for n, cell in enumerate(cells):
        got = facts(f"cur-{tab}-{n}").get("window")
        check(got == want[cell], f"in tab {tab}, over the page's {cell} area the window's pointer is {names[want[cell]]} ({want[cell]}), got {names.get(got, got)} ({got})")
away, seam = facts("cur-1-16").get("window"), facts("cur-1-17").get("window")
check(away == 0, f"off the page, in the shells' list, the pointer is the arrow again, got {names.get(away, away)} ({away})")
check(seam == 6, f"the seam at the column's edge keeps its east-west arrows, got {names.get(seam, seam)} ({seam})")
button, pointing = facts("cur-1-18").get("window"), facts("cur-1-19").get("window")
check(button == 13, f"the panel's pointer button keeps its hand, got {names.get(button, button)} ({button})")
check(pointing == 2, f"while the person points at the page for Claude the pointer is the cross, got {names.get(pointing, pointing)} ({pointing})")
import re
title = str(facts("scrolled").get("title", ""))
check(re.search(r"top:([1-9]\d*)", title) is not None, f"in the shown window the wheel alone scrolls the page, got the title {title!r}")
zoom = round(facts("zoomed").get("zoom", 0), 2)
check(zoom == 1.25, f"and Ctrl with two notches of the wheel zooms the page in two steps, got {zoom}")
pages = facts("tabs").get("pages") or []
check(len(pages) == 1 and str(pages[0].get("address", "")).endswith("page.html?second"), f"the link opens the page in a second tab, got {pages}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: over a page in the Browser panel the window's pointer is the one the page asks for (a hand, a text bar, every CSS cursor, none, a picture of the page's own), in a second tab too; off the page it is the arrow again, and the seam, the pointer button and pointing keep their own; the wheel scrolls and Ctrl with it zooms")
PYEOF
