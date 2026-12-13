#!/usr/bin/env bash
# Check: the Browser page's own questions (alert, confirm, prompt) are a card over the page, in the window's own
# look, answered from the keyboard. The page is a file; real presses and keys go through the window, which is not
# shown. It fails unless: an alert shows its words on the card and Enter closes it, and the page goes on; a confirm
# answered with Escape gives the page no; a prompt starts with the page's own words, takes what is typed, and Enter
# gives the page the words. Nothing is fetched from the network. Needs the release build and python3.
# PANEL_MODE=window runs the same steps with the page in the window's own scene. Set KEEP=<folder> to keep the
# window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.png "$KEEP"/ 2>/dev/null; }; rm -rf "$work"' EXIT
if [ -n "${PANEL_MODE:-}" ]; then
  sed "s|OUT|$work|g; 2i { \"panelMode\": \"$PANEL_MODE\", \"wait\": 500 }," "$here/page_dialogs/steps.json" > "$work/steps.json"
else
  sed "s|OUT|$work|g" "$here/page_dialogs/steps.json" > "$work/steps.json"
fi
mkdir -p "$work/home"
(cd "$work" && HOME="$work/home" HISTFILE= ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini" QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND"' \
   ECTO_BROWSER="file://$here/page_dialogs/page.html" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 60 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
a = facts("alert").get("askFacts") or {}
check(a.get("kind") == "alert" and a.get("message") == "The reel is saved.", f"an alert shows its words on the card, got {a}")
check(a.get("heading") == "This file says", f"a page in a file is named by what it is, got {a.get('heading')!r}")
after = facts("after-alert")
check(after.get("askFacts") is None and after.get("title") == "after alert", f"Enter closes it and the page goes on, got {after}")
c = facts("confirm").get("askFacts") or {}
check(c.get("kind") == "confirm" and c.get("message") == "Delete the draft?", f"a confirm asks on the card, got {c}")
check(facts("after-confirm").get("title") == "confirm:false", f"Escape gives the page no, got {facts('after-confirm').get('title')!r}")
p = facts("prompt").get("askFacts") or {}
check(p.get("kind") == "prompt" and p.get("message") == "Name the reel" and p.get("answer") == "reel", f"a prompt starts with the page's own words, got {p}")
check(p.get("selected") == "reel", f"the page's own words are chosen, so typing replaces them, got {p.get('selected')!r}")
check(facts("after-prompt").get("title") == "prompt:one", f"what is typed replaces them and goes to the page with Enter, got {facts('after-prompt').get('title')!r}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the page's alert, confirm and prompt are a card over the page, answered with Enter and Escape, and what is typed in a prompt reaches the page")
PYEOF
