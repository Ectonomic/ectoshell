#!/usr/bin/env bash
# Check: a form an MCP server asks the person for (Claude Code's Elicitation hook) is drawn over the column, in
# the server's order, and the person's answer goes back checked; an address to open is shown whole and is answered
# without anything being opened by a check; declining and closing are told apart. A stand-in posts the events from
# inside the app's own terminal. The secondary button in a form's field opens the window's menu, and Escape closes it
# and the field lets go of it. Shows no window and uses no Claude Code. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
sed "s|POST|$here/claude_hooks/post_turn.py|g; s|OUT|$work|g" "$here/forms/steps.json" > "$work/steps.json"
mkdir -p "$work/home"
(cd "$work" && HOME="$work/home" ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PY'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def state(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def said(name):
    path = work / f"{name}.txt"
    return path.read_text().strip() if path.exists() else ""
s = state("shown")
check(s.get("showing") is True and s.get("columnOpen") is True, "the form must show, with the column open")
check(s.get("writingAsks") is False, "a form is not drawn as a card in the writing box as well")
check(s.get("keys") is True, "the form must take the keyboard when it appears")
check((s.get("server"), s.get("message")) == ("issue-tracker", "Which project does this bug go in?"), f"the server's name and words, got {s.get('server')!r} {s.get('message')!r}")
check(s.get("names") == ["project", "width", "labels", "contact", "always"], f"the fields in the server's order, got {s.get('names')}")
check(s.get("values", {}).get("always") is False and s.get("values", {}).get("labels") == [], f"each field starts as the form says, got {s.get('values')}")
fm, fo, fc, fl = state("field-menu"), state("field-menu-open"), state("field-menu-closed"), state("field-menu-let-go")
check(fm.get("open") is True and [i.get("name") for i in fm.get("items", [])] == ["Cut", "Copy", "Paste", "Select all"] and fo.get("firstMenuOpen") is True,
      f"the secondary button in a form's field opens the window's menu and the field holds its selection for it, got {fm.get('open')} {fo.get('firstMenuOpen')}")
check(fc.get("open") is False and fl.get("firstMenuOpen") is False and fl.get("showing") is True, f"Escape closes the menu without a choice and the field lets go of it, got open {fc.get('open')} hold {fl.get('firstMenuOpen')}")
w = state("wrong")
check(w.get("showing") is True and w.get("problems") == {"project": "This one is needed.", "width": "This one is needed."}, f"sending with the needed fields empty names both and sends nothing, got {w.get('problems')}")
w2 = state("wrong2")
check(w2.get("showing") is True and w2.get("problems") == {"width": "A whole number, with no fraction.", "contact": "This is not an email address."}, f"each wrong value is named, got {w2.get('problems')}")
check(state("sent").get("showing") is False, "once sent, the form is gone")
form = said("form")
check(form == 'FORM {"action": "accept", "content": {"always": true, "labels": ["bug", "design"], "project": "WEB", "width": 1280}, "hookEventName": "Elicitation"}', f"the answer goes back typed, with the empty field left out, got {form!r}")
a = state("address")
check(a.get("showing") is True and a.get("address") is True and a.get("names") == [], "an address to open must show as one")
o = state("opened")
check(o.get("showing") is False and o.get("openedOutside") == "https://tracker.example.com/oauth/start?client=ectoshell-check&state=8f2c", f"opening hands the person's browser the address as sent, got {o.get('openedOutside')!r}")
check(said("address") == 'ADDRESS {"action": "accept", "hookEventName": "Elicitation"}', f"the server is told the person chose to open it, got {said('address')!r}")
check(said("declined") == 'FORM {"action": "decline", "hookEventName": "Elicitation"}', f"declining tells the server so, got {said('declined')!r}")
check(said("closed") == 'FORM {"action": "cancel", "hookEventName": "Elicitation"}', f"closing without an answer tells the server so, got {said('closed')!r}")
log = [l for l in (work / "app.log").read_text().splitlines() if l.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: an MCP server's form shows over the column in the server's order, wrong values are named and held back, the answer goes back typed; an address is shown and answered; declining and closing are told apart")
PY
