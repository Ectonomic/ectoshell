#!/usr/bin/env bash
# Check: Tab moves the keyboard through the app's buttons and controls, and the region keys leave the places Tab cannot.
# The app runs twice with no window shown and real key events go through the real windows (`winKey`, `settingsKey`).
#
# The first run walks the main window with Tab, panel by panel (Processes, Media with two pictures, Changes, Chart), and
# once with a command running and once with pictures in the terminal. Every control it walks is taken from the live item tree (every press area and tap handler
# that is shown and switched on, `tabWalk` in TestDriver.qml), so a new button is covered by being added: it fails unless
# each of them is inside a control Tab reaches, and that control was reached; each control the keyboard came to wears
# its ring (and only after the keyboard gave it the focus: Tab, Shift+Tab, F6, arrows); the walk goes round (and back
# with Shift+Tab); and it goes in reading order: the title bar, the Shells rail, the shell (session bar, then writing box
# area), then the column (tab strip, panel toolbar, panel content), and within a row left to right. Controls that only
# a pointer can use say so (`pointerOnly` on the press area) and are left out. F6 and
# Shift+F6 go through the regions (title bar, rail, shell, column) and skip a folded column; Tab in the writing box
# completes in the shell and stays in the box; Escape from a control goes back to the shell; with a program running
# in the terminal Tab and F6 go to the program (`cat -A` shows them) and Ctrl+F6 leaves; Space and Enter press an icon
# button, a tab, the Run button and, in the settings, a tick and a choice (the arrow keys move along the choices);
# a press with the pointer does not show the ring, and the same control given the keyboard as a press gives it does not
# either, while Tab does; the settings window holds Tab inside itself (and so does a menu).
# `tab_focus_page.sh` does the same for the Browser page. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home" "$work/folder"
python3 -I "$here/tab_focus/steps.py" "$work"
printf '%s\n' '#1794600000' 'git status' 'ls' > "$work/home/.bash_history"
run() {
  (cd "$work/folder" && HOME="$work/home" HISTFILE= LC_ALL=C.UTF-8 ECTO_SETTINGS_FILE="$work/$1.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
     ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/$2" timeout 150 "$app" > "$work/$1.log" 2>&1) || true
}
run main steps.json
run settings steps-settings.json
run pictures steps-pictures.json
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
ORDER = ["titlebar", "rail", "shell", "column"]
def short(s): return f"{s['region']}:{s['label'][:24]!r}"
def walk_checks(name, what, forward=True, reach=True):
    w = facts(name)
    seen = [s for s in w.get("seen", []) if s]
    check(w.get("cycled") is True and w.get("stuck") is False and len(seen) > 8, f"{what}: Tab goes all the way round, got cycled {w.get('cycled')} stuck {w.get('stuck')} after {len(seen)} controls")
    # Each control wears its ring, which the keyboard gave it.
    bare = [short(s) for s in seen if not (s["ring"] and s["byKeyboard"])]
    check(not bare, f"{what}: every control the keyboard comes to wears its ring: {bare[:5]}")
    # In reading order: regions one after the other, and inside a row left to right, a new row below.
    # (Backwards the walk begins where it was and goes round to the end first.)
    regions = [ORDER.index(s["region"]) for s in (seen if forward else seen[1:]) if s["region"] in ORDER]
    check(regions == sorted(regions, reverse=not forward), f"{what}: the regions are gone through in reading order, got {[s['region'] for s in seen]}")
    if forward:
        for a, b in zip(seen, seen[1:]):
            # (The pictures in the terminal's rows are laid out as the terminal scrolls, not as a window that is not shown draws.)
            if a["region"] != b["region"] or a["type"].startswith("Thumb") or b["type"].startswith("Thumb"):
                continue
            ay, by = a["box"][1] + a["box"][3] / 2, b["box"][1] + b["box"][3] / 2
            ax, bx = a["box"][0] + a["box"][2] / 2, b["box"][0] + b["box"][2] / 2
            ok = by > ay + 10 or (abs(by - ay) <= 10 and bx >= ax)
            # (The first control of a region may sit above where the last of the one before ended, so only inside a region.)
            check(ok, f"{what}: in the {a['region']} Tab goes from {short(a)} {a['box']} to {short(b)} {b['box']}, which is not on or after it")
    if reach:
        ids = {s["id"] for s in seen}
        loose = [f"{c['type'][:30]} in {c['parent'][:24]} ({c['label'][:24]!r}) at {c['box']}" for c in w.get("clickables", []) if c["tabbable"] is None]
        check(not loose, f"{what}: every control that can be pressed is inside one Tab reaches, not so: {loose[:6]}")
        unreached = [f"{c['type'][:30]} ({c['label'][:24]!r}) at {c['box']}" for c in w.get("clickables", []) if c["tabbable"] is not None and c["tabbable"] not in ids]
        check(not unreached, f"{what}: every control Tab should reach was reached: {unreached[:6]}")
    return w, seen
labels = {}
for panel in ("processes", "media", "changes", "chart"):
    w, seen = walk_checks(f"walk-{panel}", f"the {panel} panel showing")
    labels[panel] = [s["label"] for s in seen]
    column = [s for s in seen if s["region"] == "column"]
    after = column[[s["label"] for s in column].index("Add a panel") + 1:] if "Add a panel" in [s["label"] for s in column] else []
    check(len(after) >= 1, f"the {panel} panel showing: the panel's own controls come after the tab strip's, got {[s['label'] for s in after]}")
check(any(l.startswith("Close ") for l in labels["processes"]) and any(l == "Add a panel" for l in labels["processes"]), f"the tab strip has each tab with its close mark, then the plus, got {labels['processes']}")
check("one.png" in labels["media"] and "two.png" in labels["media"], f"the Media panel's strip of pictures is reached, got {labels['media']}")
check("Bars" in labels["chart"], f"the Chart panel's own buttons are reached, got {labels['chart']}")
w, seen = walk_checks("walk-running", "with a command running (the terminal has the keys)")
check(any(s["region"] == "shell" and s["label"].endswith("running") for s in seen), f"the session bar's tag that opens the Processes panel is reached: {[short(s) for s in seen if s['region'] == 'shell']}")
w, seen = walk_checks("walk-pictures", "with pictures in rows of the terminal (a program has the keys)")
check(any(s["type"].startswith("Thumb") for s in seen), f"each picture the terminal shows is reached by Tab, got {[short(s) for s in seen if s['region'] == 'shell']}")
w, seen = walk_checks("walk-back", "Shift+Tab", forward=False, reach=False)
fwd_ids = {s["id"] for s in facts("walk-processes").get("seen", []) if s}
check(len(seen) >= 8 and {s["id"] for s in seen} <= fwd_ids, "Shift+Tab visits the controls Tab visits")
# The region key.
r0 = facts("r0"); regions = r0.get("regions", [])
def after(start, n, step=1): return [regions[(regions.index(start) + step * i) % len(regions)] for i in range(1, n + 1)]
check(r0.get("region") == "shell", f"the keyboard begins in the shell, got {r0.get('region')}")
check([facts(f"fwd{i}").get("region") for i in range(1, 6)] == after("shell", 5), f"F6 goes to the next region each time, round, got {[facts(f'fwd{i}').get('region') for i in range(1, 6)]} for {regions}")
check([facts(f"back{i}").get("region") for i in range(1, 6)] == after("shell", 5, -1), f"Shift+F6 goes to the one before each time, got {[facts(f'back{i}').get('region') for i in range(1, 6)]}")
folded = [facts(f"folded{i}").get("region") for i in (1, 2, 3)]
check("column" not in folded and len(set(folded)) == 3 and facts("folded1").get("regions") == [r for r in regions if r != "column"], f"a folded column is left out of the way round, got {folded}")
# Tab in the writing box.
bt = facts("box-tab")
check(bt["box"]["typing"] is True and bt["keyboardItem"] is None and bt["box"]["text"] == "ls tab-focus-unique-file.txt ", f"Tab in the writing box goes to the shell, which completes the name, and the keyboard stays in the box, got {bt['box']} {bt['keyboardItem']}")
bb = facts("box-backtab")
check(bb["box"]["typing"] is True and bb["keyboardItem"] is None, f"Shift+Tab in the box stays in the box too, got {bb['box']}")
check(facts("to-column-s").get("region") == "column" and facts("to-column")["at"]["ring"] is True and facts("escaped-s").get("region") == "shell" and facts("escaped")["box"]["typing"] is True, f"F6 leaves the box and Escape from the control it reached goes back to the box, got {facts('to-column-s').get('region')} then {facts('escaped-s').get('region')} typing {facts('escaped')['box']['typing']}")
# Space and Enter.
for name, label in (("until-column", "Fold the side panels"), ("until-tab", "Changes"), ("until-run", "Run")):
    check(facts(name).get("found") is True and facts(name)["at"]["label"] == label, f"Tab reaches '{label}', got {facts(name)}")
check(facts("space-fold").get("columnOpen") is False and facts("enter-unfold").get("columnOpen") is True, f"Space presses an icon button and Enter presses it again, got {facts('space-fold').get('columnOpen')} then {facts('enter-unfold').get('columnOpen')}")
check(facts("enter-tab").get("panel") == "changes", f"Enter on a tab brings its panel forward, got {facts('enter-tab').get('panel')}")
lines = [l.strip() for l in (work / "after-run.txt").read_text().splitlines()] if (work / "after-run.txt").exists() else []
check("tabbed-run" in lines, f"Space on the Run button runs the words in the box, got {lines[-4:]}")
# The ring is the keyboard's.
check(facts("after-press").get("keyboardItem") is None and facts("after-press")["at"]["ring"] is False and facts("pressed").get("columnOpen") is False, f"a press of the pointer on a control does it and shows no ring, got {facts('after-press')['at']['ring']}, columnOpen {facts('pressed').get('columnOpen')}")
check(facts("ring-by-key")["at"]["ring"] is True, "Tab brings the ring")
check(facts("ring-by-mouse")["at"]["ring"] is False and facts("ring-by-mouse")["at"]["label"] == facts("ring-by-key")["at"]["label"], f"the same control given the keyboard as a press gives it shows no ring, got {facts('ring-by-mouse')['at']['ring']}")
check(facts("ring-by-tab-again")["at"]["ring"] is True, "and the ring is there again when Tab gives it")
# The terminal.
check(facts("terminal-tab")["at"]["type"] == "TerminalView" and facts("terminal-tab")["box"]["termKeys"] is True, f"Tab in the terminal stays in the terminal, got {facts('terminal-tab')['at']['type']}")
screen = (work / "terminal.txt").read_text() if (work / "terminal.txt").exists() else ""
check(any("^I" in l and "^[[17~" in l and l.rstrip().endswith("$") for l in screen.splitlines()), f"Tab and F6 reached the program in the terminal (cat -A shows ^I and ^[[17~), got {[l for l in screen.splitlines() if l.strip()][-4:]}")
check(facts("terminal-f6-s").get("region") == "shell", f"F6 with a program in the terminal is the program's, got {facts('terminal-f6-s').get('region')}")
tc = facts("terminal-ctrl-f6")
check(facts("terminal-ctrl-f6-s").get("region") == "column" and tc["at"]["ring"] is True, f"Ctrl+F6 leaves the terminal, got {facts('terminal-ctrl-f6-s').get('region')}")
check(facts("terminal-escaped")["box"]["termKeys"] is True, "Escape goes back to the terminal that has the keys")
# The settings window and a menu.
w = facts("walk-settings")
seen = [s for s in w.get("seen", []) if s]
check(w.get("cycled") is True and w.get("stuck") is False and len(seen) > 12, f"Tab goes round inside the settings window, got cycled {w.get('cycled')} after {len(seen)}")
ids = {s["id"] for s in seen}
loose = [f"{c['type'][:30]} ({c['label'][:24]!r}) at {c['box']}" for c in w.get("clickables", []) if c["tabbable"] is None or c["tabbable"] not in ids]
check(not loose, f"every tick, choice and button of the settings is reached by Tab: {loose[:6]}")
check(all(s["region"] == "settings" for s in seen) and all(s["ring"] for s in seen if s["type"] != "SettingsCard_QMLTYPE_1" and not s["type"].startswith("SettingsCard")), "the settings' own controls wear the ring")
back = facts("walk-settings-back")
check(back.get("cycled") is True and len(back.get("seen", [])) > 12, "Shift+Tab goes round inside the settings window too")
main = facts("main-during-settings")
check(main["at"]["type"] == "QQuickTextEdit" and main["box"]["typing"] is True, f"the main window's keyboard is not moved by keys in the settings, got {main['at']['type']}")
check(facts("until-tick").get("found") is True, "Tab reaches 'Show commands as blocks' in the settings")
check([facts(n).get("blocks") for n in ("tick-before", "tick-space", "tick-enter")] == [True, False, True], f"Space turns a tick and Enter turns it back, got {[facts(n).get('blocks') for n in ('tick-before', 'tick-space', 'tick-enter')]}")
check(facts("seg-right")["at"]["label"] == "Walk command history" and facts("seg-space").get("upDown") == "history" and facts("seg-left")["at"]["label"] == "Move the cursor", f"the arrow keys move along a segmented choice and Space picks one, got {facts('seg-right')['at']['label']}, {facts('seg-space').get('upDown')}, {facts('seg-left')['at']['label']}")
check(facts("menu-open").get("menuOpen") is True and facts("menu-tab").get("menuOpen") is True and facts("menu-backtab").get("menuOpen") is True, "Tab and Shift+Tab leave an open menu open")
mt = facts("menu-tab-focus")
check(mt["at"]["type"] == "QQuickTextEdit" and mt["keyboardItem"] is None, f"Tab in a menu does not move the window's keyboard, got {mt['at']['type']} {mt['keyboardItem']}")
check(facts("menu-closed").get("menuOpen") is False, "Escape closes the menu")
for run in ("main", "settings", "pictures"):
    log = [x for x in (work / f"{run}.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ") and "mime_util_xdg" not in x]
    check(not log, f"the {run} run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: Tab goes through every control in reading order with a ring only for the keyboard, F6 and Escape go between regions and back, Space and Enter press, and Tab stays inside the terminal, the writing box, the settings and a menu")
PYEOF
