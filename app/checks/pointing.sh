#!/usr/bin/env bash
# Check: pointing in the Browser panel. With the pointer button on, a press on the page does not reach the page:
# it marks the thing a person would name (the button, not the word inside it), a note opens, and the two reach
# Claude Code as the person's own message. Inside the app's terminal a stand-in named "claude" writes down what it
# is given. When the stand-in ends by itself the shell is left at its prompt and the Usage tab is grayed; closing the
# row of a shell with the stand-in in it asks first, then closes the shell, and the stand-in ends with it. Shows no
# window and uses no Claude Code. Needs the release build and python3. Set KEEP=<folder> to keep
# the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
cleanup() {
  # End the stand-in if it outlived the app: only this user's processes whose command line names this check's folder.
  for pid in $(pgrep -u "$(id -u)" -f "$here/pointing/claude $work" || true); do kill "$pid" 2>/dev/null || true; done
  [ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT
sed "s|STANDIN|$here/pointing/claude|g; s|OUT|$work|g" "$here/pointing/steps.json" > "$work/steps.json"
page="file://$here/pointing/page.html"
(cd "$work" && QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" ECTO_BROWSER="$page" timeout 120 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" "$page" <<'PY'
import json, sys, pathlib
work, page = pathlib.Path(sys.argv[1]), sys.argv[2]
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text()) or {}
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
check(facts("before").get("listener") is False, "with a plain shell in the terminal there is nobody to point things out to")
check(facts("nobody").get("pointing") is False, "pointing must not switch on while there is no Claude Code to tell")
without, with_claude = facts("without-claude"), facts("with-claude")
check("usage" not in (without.get("panels") or ["usage"]), f"a plain shell has no Usage panel until it is added, got {without.get('panels')}")
check("usage" in (with_claude.get("panels") or []) and with_claude.get("panel") == without.get("panel") and with_claude.get("panel") != "usage",
      f"Claude Code starting brings the Usage panel into the tabs and leaves the panel in view as it was, got {with_claude.get('panels')} showing {with_claude.get('panel')!r} (before: {without.get('panel')!r})")
dims = lambda f: {t["key"]: t.get("dim") for t in (f.get("tabs") or {}).get("tabs", [])}
check(dims(with_claude).get("usage") is False and dims(facts("after-claude")).get("usage") is True,
      f"the Usage tab is grayed once no Claude Code runs in the shell, and not while one does, got {dims(with_claude).get('usage')} then {dims(facts('after-claude')).get('usage')}")
ended = facts("ended-claude")
stays = (work / "ended-claude.txt").read_text() if (work / "ended-claude.txt").exists() else ""
check(ended.get("tailKind") == "shell" and ended.get("shows") is True and "SHELL-STAYS" in stays,
      f"when Claude Code ends by itself the shell is left at its prompt, taking commands, got the box on {ended.get('tailKind')!r} (shows: {ended.get('shows')}) and the screen {stays.strip().splitlines()[-2:]}")
asks, shut = facts("close-asks"), facts("closed-claude")
row = (asks.get("shells") or [{}])[0]
check(asks.get("rows") == 1 and row.get("confirming") is True and row.get("closeWord") == "End claude?",
      f"the first press on the close button of a Claude Code session's row asks, and closes nothing, got {asks.get('rows')} rows, asking {row.get('confirming')} {row.get('closeWord')!r}")
check(shut.get("rows") == 0,
      f"the second press closes the shell with the Claude Code in it: no row is left in the rail, got {[(s.get('name'), s.get('program')) for s in shut.get('shells', [])]}")
after = (work / "after-close.txt").read_text() if (work / "after-close.txt").exists() else ""
check("GONE-1" in after and (work / "heard-again.txt.ended").exists(),
      f"and the Claude Code that ran in the closed shell has ended while the app still runs, got the screen {after.strip().splitlines()[-2:]}")
p = facts("pointed")
at = p.get("pointed") or {}
check(p.get("listener") is True and p.get("pointing") is True, "with Claude Code in front, pointing switches on")
check(p.get("title") == "presses 0", f"a press while pointing must not reach the page, the page counted {p.get('title')!r}")
check((at.get("kind"), at.get("text"), at.get("selector")) == ("button", "Play the reel 15 s", "button.btn.reel-play"),
      f"a press on a button's words marks the button, got {at.get('kind')!r} {at.get('text')!r} {at.get('selector')!r}")
check((at.get("x"), at.get("y"), at.get("h"), at.get("round")) == (24, 40, 48, 24), f"the mark sits on the button, got {at}")
check(p.get("noteShown") is True and p.get("noteSent") is False, "a note opens for what was pointed at")
s = facts("sent")
check(s.get("noteSent") is True and s.get("noteText") == "Say 15 seconds, not 15 s. Keep it on one line.", "the note shows as sent, with its words")
l = facts("link").get("pointed") or {}
check((l.get("kind"), l.get("text"), l.get("selector")) == ("link", "recent work", "a"), f"pointing again takes the next thing, got {l}")
o = facts("off")
check(o.get("pointing") is False and o.get("pointed") is None, "switching pointing off lets go of the mark")
check(facts("after").get("title") == "presses 1", f"with pointing off a press reaches the page again, the page counted {facts('after').get('title')!r}")
heard = (work / "heard.txt").read_text().splitlines() if (work / "heard.txt").exists() else []
want = [f'I pointed at the button "Play the reel 15 s" in the Browser panel (page {page}, selector button.btn.reel-play). Say 15 seconds, not 15 s. Keep it on one line.',
        f'I pointed at the link "recent work" in the Browser panel (page {page}#work, selector a).'.replace("#work", "")]
check(heard == want, f"Claude Code must be given each pointing as one message, got {heard}")
# Two lines are expected, both from Qt's browser as it starts.
log = [l for l in (work / "app.log").read_text().splitlines() if l.strip() and "DevTools listening" not in l and "GBM is not supported" not in l]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a press while pointing stays off the page, marks the thing a person would name, and reaches Claude Code with the note as one message; Claude Code ending leaves the shell, and closing its row closes the shell with it")
PY
