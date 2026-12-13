#!/usr/bin/env bash
# Check: the window is light or dark, and a window that is open turns with the desktop. The app is started held to
# dark (ECTO_SCHEME, which stands in for what the desktop says, since a check cannot change the person's desktop),
# a real shell prints a line, and the window is turned to light while the shell runs; then the same the other way
# round. It fails unless: held to dark the terminal, the rail and the title bar are dark in the window's own
# picture and the terminal's words are light on it; turned to light, the terminal and the rail are light (the
# title bar stays dark in daylight, as the mock draws it), the terminal's ground is the theme's own, the words
# already printed are dark on it, and the tab's icon is drawn in dark ink too; and the other way round ends the same as the
# first run began. Uses no Claude Code; the person's settings and desktop are not touched. Needs the release build
# and python3. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && for run in dark light; do for shot in "$work/$run"/*.png; do [ -f "$shot" ] && cp "$shot" "$KEEP/$run-$(basename "$shot")"; done; done; rm -rf "$work"' EXIT
mkdir -p "$work/home" "$work/folder"
run() {
  mkdir -p "$work/$1"
  sed "s|OUT|$work/$1|g; s|FIRST|$1|g; s|SECOND|$2|g" "$here/scheme/steps.json" > "$work/$1.steps.json"
  (cd "$work/folder" && HOME="$work/home" HISTFILE= LC_ALL=C.UTF-8 ECTO_SCHEME="$1" ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
     ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/$1.steps.json" timeout 60 "$app" > "$work/$1.log" 2>&1) || true
}
run dark light
run light dark
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(run, name):
    try: return json.loads((work / run / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{run}/{name}: nothing was written ({e})"); return {}
def bright(color):
    try: return (int(color[1:3], 16) * 299 + int(color[3:5], 16) * 587 + int(color[5:7], 16) * 114) / 1000
    except Exception: return -1
def judge(f, light, when):
    seen = f.get("seen") or {}
    levels = {name: bright(seen.get(name) or "") for name in ("terminal", "rail")}
    # The title bar stays dark in daylight (the mock's `.app.light .titlebar`).
    check(0 <= bright(seen.get("title") or "") <= 50, f"{when}, the title bar is dark, got {seen.get('title')}")
    check(f.get("light") is light, f"{when}, the theme is {'light' if light else 'dark'}, got light {f.get('light')}")
    if light:
        check(all(v >= 225 for v in levels.values()), f"{when}, the terminal and the rail are light, got {seen}")
    else:
        check(all(0 <= v <= 50 for v in levels.values()), f"{when}, the terminal and the rail are dark, got {seen}")
    check(seen.get("terminal") == (f.get("theme") or {}).get("terminal"), f"{when}, the terminal's ground is the theme's own, got {seen.get('terminal')} for {(f.get('theme') or {}).get('terminal')}")
    ink = f.get("ink") or {}
    area = ink.get("width", 0) * ink.get("height", 0)
    # The measure counts pixels lighter than mid gray: light words on dark are a small share, dark words on light
    # leave most of the cells lit and some not.
    share = ink.get("lit", 0) / area if area else -1
    check(ink.get("found") and (0.5 < share < 0.97 if light else 0.03 < share < 0.5), f"{when}, the words are {'dark on light' if light else 'light on dark'}, got {share:.2f} of their cells lit")
    # An icon's line is drawn in the ink of the ground it is on now: some of its pixels are lit and some are not.
    glyph = ink.get("glyph") or {}
    spot = glyph.get("width", 0) * glyph.get("height", 0)
    check(spot > 0 and 0 < glyph.get("lit", 0) < spot, f"{when}, the tab's icon is in the ink of the ground it is on, got {glyph.get('lit')} of {spot} pixels lit")
judge(facts("dark", "dark"), False, "held to dark")
judge(facts("dark", "light"), True, "turned to light while the shell runs")
judge(facts("light", "light"), True, "held to light")
judge(facts("light", "dark"), False, "turned to dark while the shell runs")
for name in ("dark", "light"):
    log = [x for x in (work / f"{name}.log").read_text().splitlines() if x.strip()]
    check(not log, f"the {name} run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the window is dark or light as it is held, and an open window with a running shell turns from one to the other, words already printed and all")
PYEOF
