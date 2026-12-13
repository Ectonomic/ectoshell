#!/usr/bin/env bash
# Check: Claude Code's Remote Control shows on the session bar, beside how full the context is. A stand-in named
# "claude" draws Claude Code's own mark for Remote Control at the right end of its footer's row, as Claude Code
# 2.1.328 was seen to: "/rc" alone in its color for success, for a warning or for an error, or written out ("/rc
# reconnecting"). It fails unless: the bar's far end says "Remote Control" with its phone in the color for success
# for the mark in that color, "Remote Control failed" in the color for an error and "Remote Control connecting" in
# the color for a warning, and takes the word when the mark is written out; the tag stands inside the bar, past the
# folder; the shell's row carries no word of it; the mark is not among the words at the writing box's foot; the
# hover card says how Remote Control stands; what was read holds while Claude Code's list covers its footer; a mark
# that goes is believed only after three seconds; and the bar says nothing once Claude Code has ended. Shows no
# window and uses no Claude Code. Needs the release build, bash and python3. Set KEEP=<folder> to keep the window's
# pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
cleanup() {
  for pid in $(pgrep -u "$(id -u)" -f "$here/prompt_box/claude $work" || true); do kill "$pid" 2>/dev/null || true; done
  [ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.png "$KEEP"/ 2>/dev/null || true; }
  rm -rf "$work"
}
trap cleanup EXIT
sed "s|STANDIN|$here/prompt_box/claude|g; s|OUT|$work|g" "$here/remote_control/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def remote(name):
    said = facts(name).get("remote") or {}
    return said.get("words"), said.get("tone")
check(remote("active") == ("Remote Control", "success"), f"Claude Code's mark in its color for success reads as Remote Control on, said on the session bar with the phone in the color for success, got {remote('active')!r}")
at = facts("active").get("remote") or {}
check(at.get("width", 0) > 0 and at.get("x", -1) > at.get("folderEnd", 1e9) and at.get("x", 0) + at.get("width", 0) <= at.get("barWidth", 0) - 12 + 0.5,
      f"the tag stands inside the bar, past the folder, got {at}")
row = (facts("active-rail").get("shells") or [{}])[0]
check("remote" not in row, f"the shell's row carries no word of Remote Control, got {row.get('remote')!r}")
box = facts("active-box")
check(box.get("footer") == "⏸ manual mode on", f"the mark is not among the words at the writing box's foot, got {box.get('footer')!r}")
card = facts("card")
said = [row for row in card.get("facts", []) if row and row[0] == "Remote"]
check(said == [["Remote", "Remote Control is on: your phone can reach this session"]], f"the hover card says Remote Control is on, got {said} of {card.get('facts')}")
check(remote("listed") == ("Remote Control", "success"), f"what was read holds while Claude Code's own list covers its footer, got {remote('listed')!r}")
check(remote("failed") == ("Remote Control failed", "error"), f"the mark in the color for an error reads as failed, got {remote('failed')!r}")
check(remote("connecting") == ("Remote Control connecting", "warning"), f"the mark in the color for a warning reads as connecting, got {remote('connecting')!r}")
check(remote("words") == ("Remote Control reconnecting", "warning") and facts("words-box").get("footer") == "⏸ manual mode on",
      f"a mark written out gives its own word and stays out of the box's foot, got {remote('words')!r} and {facts('words-box').get('footer')!r}")
check(remote("just-off") == ("Remote Control reconnecting", "warning") and remote("off") == ("", ""), f"a mark that goes is believed after three seconds, not at once, got {remote('just-off')!r} then {remote('off')!r}")
check(remote("back") == ("Remote Control", "success"), f"a mark that comes back shows at once, got {remote('back')!r}")
check(remote("ended") == ("", ""), f"with Claude Code ended the bar says nothing of Remote Control, got {remote('ended')!r}")
log = [l for l in (work / "app.log").read_text().splitlines() if l.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: Claude Code's mark for Remote Control is read by its word or its color and said on the session bar and the hover card, stays off the shell's row and out of the box's foot, holds while a list covers it, and goes with Claude Code")
PYEOF
