#!/usr/bin/env bash
# Check: the button that adds a panel. The plus at the end of the column's tab bar, pressed with the pointer through
# the real window with no window shown, opens a menu of the panels there are, and each one chosen opens in the
# column whether or not Claude has given it anything: Media and Changes with nothing in them yet, Chart on a table
# of one row to fill in, and Browser on no page with the keyboard in its address, where a typed address loads. A
# panel that is open is shown and not opened twice; one opened empty closes like any other and comes back from the
# plus. Uses no Claude Code and nothing from the network: the one page is a file the check writes. The person's
# settings are not touched. Needs the release build and python3. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
printf '<!doctype html><title>A page from a file</title><p>Here.</p>\n' > "$work/page.html"
python3 -I "$here/panel_add/steps.py" "$work/steps.json" "$work" "file://$work/page.html"
(cd "$work" && ECTO_SETTINGS_FILE="$work/settings.ini" QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND"' \
   QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}

start = facts("start")
bar = start.get("tabs") or {}
plus = bar.get("add") or {}
last = max([t["x"] + t["width"] for t in bar.get("tabs", [])] or [0])
check(start.get("panels") == ["processes"], f"a new shell's column starts with Processes alone, got {start.get('panels')}")
check(plus.get("width", 0) >= 24 and plus.get("x", 0) > start.get("width", 0) - 40 and last < plus.get("x", 0) - plus.get("width", 0) / 2,
      f"the plus sits at the right end of the tab bar, clear of the tabs, got {plus} with tabs to {last} in a bar {start.get('width')} wide")

menu = facts("menu")
names = [i["name"] for i in menu.get("items", [])]
check(menu.get("open") is True and menu.get("head") == "Add a panel", f"a press on the plus opens the menu headed Add a panel, got open {menu.get('open')} head {menu.get('head')!r}")
check(names == ["Browser", "Chart", "Changes", "Media", "Processes", "Usage"], f"the menu lists the panels there are, got {names}")
# It hangs from the plus: the desktop is asked for the button's own rectangle (the menu's right edge on the button's), to turn the menu over
# where there is no room under it.
hang, ask = menu.get("hangs", [0, 0, 0, 0]), menu.get("placement") or {}
check(0 < hang[2] < 60 and 0 < hang[3] < 60 and abs(menu.get("asked", [0, 0])[1] - (hang[1] + hang[3] + 4)) < 1.5 and all(abs(x - y) <= 1 for x, y in zip(ask.get("rect", [0, 0, 0, 0]), hang)) and ask.get("anchor") == 10 and ask.get("gravity") == 12,
      f"the menu hangs from the plus's button: its rectangle is asked of the desktop, anchored at its bottom left, with the menu under its foot, got {hang} and {ask} for {menu.get('asked')}")

media = facts("media")
check(media.get("panels") == ["processes", "media"] and media.get("panel") == "media" and media.get("media") == 0,
      f"Media chosen opens with nothing in it yet and shows, got {media.get('panels')} showing {media.get('panel')} holding {media.get('media')}")
check(facts("menu-after").get("open") is False, "the menu closes once a panel is chosen")
keys = facts("menu-keys")
check(keys.get("open") is True and keys.get("at") == 2, f"Down three times in the menu is on its third row, got row {keys.get('at')} open {keys.get('open')}")
changes = facts("changes")
check(changes.get("panels") == ["processes", "changes", "media"] and changes.get("panel") == "changes", f"Enter on that row opens Changes, before Claude has changed a file, got {changes.get('panels')} showing {changes.get('panel')}")

chart = facts("chart")
page = facts("chart-page")
check(chart.get("panel") == "chart" and chart.get("chartLive") is True, f"Chart chosen opens a chart, got {chart.get('panel')} live {chart.get('chartLive')}")
check(page.get("rows") == 1 and str(page.get("outcome", "")).startswith("ok:1:bar"), f"the chart starts as a table of one row to fill in, and draws, got rows {page.get('rows')} outcome {page.get('outcome')!r}")
check("<b>You</b></font> opened the chart" in page.get("news", ""), f"its foot says the person opened it, got {page.get('news')!r}")

browser = facts("browser")
blank = facts("browser-blank")
check(browser.get("panel") == "browser" and browser.get("browserLive") is True, f"Browser chosen opens a browser, got {browser.get('panel')} live {browser.get('browserLive')}")
check(blank.get("blank") is True and blank.get("editing") is True and blank.get("fieldText") == "", f"with no page yet the keyboard is in its empty address, got {blank}")
address = "file://" + str(work / "page.html")
typed = facts("browser-typed")
check(typed.get("fieldText") == address, f"what is typed next goes into the address, got {typed.get('fieldText')!r}")
went = facts("browser-went")
check(went.get("address") == address and went.get("blank") is False, f"and Enter loads it, got {went.get('address')!r}")
everything = facts("all")
check(everything.get("panels") == ["processes", "browser", "changes", "media", "chart"], f"all five are open, in the bar's own order, got {everything.get('panels')}")
bar = everything.get("tabs") or {}
last = max([t["x"] + t["width"] for t in bar.get("tabs", [])] or [0])
check(last <= bar.get("add", {}).get("x", 0) - bar.get("add", {}).get("width", 0) / 2, f"five tabs still leave the plus its place, got tabs to {last} and the plus at {bar.get('add')}")

again = facts("media-again")
check(again.get("panels") == everything.get("panels") and again.get("panel") == "media", f"a panel that is open is shown, not opened twice, got {again.get('panels')} showing {again.get('panel')}")
check("media" not in facts("media-closed").get("panels", ["media"]), "a panel opened empty closes from its tab")
check("changes" not in facts("changes-closed").get("panels", ["changes"]), "and so does Changes")
back = facts("changes-back")
check("changes" in back.get("panels", []) and back.get("panel") == "changes", f"the plus brings a closed panel back, got {back.get('panels')} showing {back.get('panel')}")
check("usage" in facts("usage").get("panels", []) and facts("usage").get("panel") == "usage", f"Usage is added from the plus like the rest, got {facts('usage').get('panels')}")

if failures:
    print("FAILED")
    for f in failures: print(" -", f)
    log = (work / "run.log").read_text()[-1500:] if (work / "run.log").exists() else ""
    if log.strip(): print(log)
    sys.exit(1)
print("ok: the plus at the end of the tab bar opens the menu of panels, and each chosen opens in the column: Media and Changes empty, Chart on a row to fill in, Browser with the keyboard in its address; an open one is shown, and one closed comes back")
PYEOF
