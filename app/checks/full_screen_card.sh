#!/usr/bin/env bash
# Check: a card that asks the person is in the shell's window, under a full screen window, so full screen is left when
# one arrives (the request is posted from a command typed straight into the terminal, so the shell does not bring its Processes
# panel forward over the page), as a browser leaves it for a permission prompt; and when something other than the person changes the
# panel while one is full, the keyboard is not left with nothing. With the Browser panel's page full (a real press on its
# own button, no window shown): a made-up permission request from Claude Code arrives and the page leaves full screen
# (the shell says none, the full screen window is asked to go, the browser itself has left it) with the keyboard in the
# shell's writing box or terminal; the same for a form an MCP server asks for, whose card holds the keyboard; and when
# the panel showing is changed while the page is full (as Claude's showPanel does), full screen ends and the keyboard is
# in the writing box or the terminal and not nowhere. Shows no window and uses no real Claude Code. Needs the release
# build, python3 and bash.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed "s|POST|$here/claude_hooks/post_turn.py|g; s|OUT|$work|g" "$here/full_screen/card_steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder" "$work/answers"
(cd "$work/folder" && NOTICE_LOG="$work/notices.log" NOTICE_ANSWERS="$work/answers" ECTO_NOTICE_PROGRAM="$here/notices/notify" HOME="$work/home" HISTFILE= ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini" QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND"' \
   ECTO_BROWSER="file://$here/full_screen/page.html" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
shell = ("writing", "terminal")
def isFull(name):
    f = facts(name)
    check(f.get("fullPanel") == "browser" and f.get("fullWanted") is True and (f.get("full") or {}).get("asked") == 5, f"{name}: the page is full to begin with, got {f.get('fullPanel')!r} asked {(f.get('full') or {}).get('asked')}")
def isLeft(name, page, how, keyboard):
    f, p = facts(name), facts(page)
    check(f.get("fullPanel") == "" and f.get("fullWanted") is False and (f.get("full") or {}).get("asked") == 0, f"{how}: full screen is left and the full screen window is asked to go, got {f.get('fullPanel')!r} asked {(f.get('full') or {}).get('asked')}")
    check(p.get("engineFull") is False and (f.get("browser") or {}).get("inHost") is False, f"{how}: the browser itself has left full screen and the panel is back in the column, got engineFull {p.get('engineFull')} in the full screen window {(f.get('browser') or {}).get('inHost')}")
    check(f.get("keyboard") in keyboard, f"{how}: the keyboard is with {' or '.join(keyboard)}, got {f.get('keyboard')!r}")
isFull("full1"); isFull("full2"); isFull("full3"); isFull("noticed-full")
isLeft("asked", "asked-page", "a permission request arrives", shell)
check(facts("answered").get("fullPanel") == "", "the answer leaves the page where it was, out of full screen")
isLeft("formed", "formed-page", "a form arrives", ("form",))
check(facts("form-gone").get("keyboard") in shell, f"once the form is gone the keyboard is back in the shell, got {facts('form-gone').get('keyboard')!r}")
isLeft("noticed", "noticed-page", "the way to the shell is taken on the desktop's notice of a request that waits", shell)
isLeft("other", "other-page", "the panel showing is changed while the page is full", shell)
check(facts("other").get("panel") == "changes", f"the other panel is the one showing, got {facts('other').get('panel')!r}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")
       and "mime_util_xdg.cc" not in x]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a permission request and a form leave full screen and the keyboard is in the shell, and a panel changed under a full page leaves full screen with the keyboard in the shell")
PYEOF
