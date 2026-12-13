#!/usr/bin/env bash
# Check: a shell's commands show as blocks. The app starts a real bash (or zsh, or fish: `blocks.sh zsh`, `blocks.sh
# fish`) the way it starts the person's own shell
# (no program named), with a home folder of the check's own, and three commands are run from the writing box: one
# that prints two lines, one that fails, and one left running. It fails unless: each command is a block on its own
# rows, one under the other; the failed one is marked failed with bash's own exit code, and the others are not;
# each block's output and the command as typed can be read back; the running one is running until Ctrl C ends it,
# with the code of a command ended that way; running a block again runs its command; each command stands on one line after its folder,
# as in any shell, and not after the person's prompt; a press on a block chooses it and a
# press on it again lets it go; the Processes panel names the exit code of the command that was ended; with "Keep my own prompt" set the person's prompt stays and the command is still
# a block; and with blocks switched off in the settings a shell's commands are not blocks. Uses no Claude Code;
# the person's settings and shell setup are not touched. Needs the release build, the shell and python3; a zsh or a
# fish that is not on PATH is named by ECTO_CHECK_ZSH or ECTO_CHECK_FISH, and without one the check says it was not
# run. Set KEEP=<folder> to keep the window's picture.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
kind=${1:-bash}
case $kind in
  bash) shell=$(command -v bash || true) ;;
  zsh) shell=${ECTO_CHECK_ZSH:-$(command -v zsh || true)} ;;
  fish) shell=${ECTO_CHECK_FISH:-$(command -v fish || true)} ;;
  *) echo "blocks.sh bash, zsh or fish"; exit 2 ;;
esac
if [ -z "$shell" ] || [ ! -x "$shell" ]; then
  echo "not run: $kind is not installed (name one with ECTO_CHECK_${kind^^})"
  exit 0
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/blocks/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
# The person's own setup, in miniature: a prompt of their own.
case $kind in
  bash) printf 'PS1="check\\$ "\n' > "$work/home/.bashrc" ;;
  zsh)
    printf "PROMPT='check\$ '\n" > "$work/home/.zshrc"
    # A zsh that is not installed finds its own modules (the line editor) beside it.
    modules=$(cd "$(dirname "$shell")/.." && pwd)/lib64/zsh/$("$shell" -fc 'print -r -- $ZSH_VERSION')
    [ ! -d "$modules" ] || printf 'module_path=(%q $module_path)\n' "$modules" > "$work/home/.zshenv" ;;
  # (With no welcome lines, so the prompt is the first row, as with the other shells.)
  fish) mkdir -p "$work/home/.config/fish" && printf "set -g fish_greeting\nfunction fish_prompt\n    printf 'check\$ '\nend\n" > "$work/home/.config/fish/config.fish" ;;
esac
(cd "$work/folder" && HOME="$work/home" SHELL="$shell" LC_ALL=C.UTF-8 ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/run.log" 2>&1) || true
# The same shell with blocks switched off in the settings.
sed "s|OUT|$work|g" "$here/blocks/off.json" > "$work/off.steps.json"
printf '[Rail]\nblocks=false\n' > "$work/off.ini"
(cd "$work/folder" && HOME="$work/home" SHELL="$shell" LC_ALL=C.UTF-8 ECTO_SETTINGS_FILE="$work/off.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_SCRIPT="$work/off.steps.json" timeout 60 "$app" > "$work/off.log" 2>&1) || true
# And with the person's own prompt kept.
sed "s|OUT|$work|g" "$here/blocks/own.json" > "$work/own.steps.json"
printf '[Rail]\nownPrompt=true\n' > "$work/own.ini"
(cd "$work/folder" && HOME="$work/home" SHELL="$shell" LC_ALL=C.UTF-8 ECTO_SETTINGS_FILE="$work/own.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_SCRIPT="$work/own.steps.json" timeout 60 "$app" > "$work/own.log" 2>&1) || true
python3 -I - "$work" "$kind" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
kind = sys.argv[2]
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
r = facts("running")
blocks = r.get("blocks") or []
lh = r.get("lineHeight", 22)
check(len(blocks) == 3, f"three commands are three blocks, got {len(blocks)}: {[b.get('command') for b in blocks]}")
if len(blocks) == 3:
    one, bad, going = blocks
    check((one["command"], one["output"], one["failed"], one["running"], one["code"]) == ("echo one; echo two", "one\ntwo", False, False, 0),
          f"the first block is its command and what it printed, ended well, got {one}")
    check(one["height"] == 3 * lh and bad["y"] == one["y"] + one["height"] and going["y"] == bad["y"] + bad["height"],
          f"each block is on its own rows, one under the other, got {[(b['y'], b['height']) for b in blocks]} with rows {lh} tall")
    check(bad["command"] == "ls /no-such-folder-ecto" and bad["failed"] is True and bad["code"] == 2 and "No such file" in bad["output"],
          f"the command that failed is marked failed with {kind}'s own exit code, got {bad}")
    check(going["command"] == "sleep 30" and going["running"] is True and going["failed"] is False, f"the command left running is running, got {going}")
# The block's head is Ectoshell's own: the folder (and no prompt of the person's) on a line, the command under it.
screen = (work / "screen.txt").read_text().splitlines() if (work / "screen.txt").exists() else []
headed = [l for l in screen if l.split() == [str(work / "folder"), "echo", "one;", "echo", "two"]]
check(len(headed) >= 1 and not any("check$" in l for l in screen),
      f"each command stands on one line after its folder, as in any shell, and not after the person's prompt, got {screen[:4]}")
# While the shell waits: the box carries the prompt's words before the cursor (with Ectoshell's own prompt, the
# folder), and the prompt is on the screen too, where it shows as soon as the command before it has ended. With
# the person's own prompt the box carries theirs.
idle = facts("box-idle")
check(idle.get("prefix") == str(work / "folder") and idle.get("shows") is True, f"with Ectoshell's own head the writing box carries the folder, got {idle.get('prefix')!r} (box shows: {idle.get('shows')})")
check(idle.get("prefixWide", 0) > 20 and idle.get("cursorAt", 0) >= idle.get("prefixWide", 1e9) + 5, f"and the cursor stands after it, got the cursor at {idle.get('cursorAt')} and words {idle.get('prefixWide')} wide")
painted = idle.get("painted") or [0, 0]
check(painted[0] >= 0 and idle.get("tailRow") == 0 and idle.get("tailHeight") == 0, f"the waiting prompt is drawn on the screen too, and takes no room from under the box, got rows at {painted[:3]}, the prompt on row {idle.get('tailRow')} and {idle.get('tailHeight')} pixels kept for it")
check(facts("box-own").get("prefix") == "check$", f"with the person's own prompt kept, the box carries its words, got {facts('box-own').get('prefix')!r}")
named = (facts("rail-idle").get("name"), facts("rail-running").get("name"))
check(all(n.strip() for n in named), f"the shell's row in the rail has a name at its prompt and while a command runs, got {named}")
c = facts("chosen").get("blocks") or []
check([b.get("chosen") for b in c] == [True, False, False], f"a press on a block chooses it and no other, got {[b.get('chosen') for b in c]}")
check(not any(b.get("chosen") for b in facts("let_go").get("blocks") or [{"chosen": True}]), "a press on the chosen block lets it go")
done = [r for r in facts("processes").get("finished") or [] if r.get("command") == "sleep 30"]
check(len(done) == 1 and done[0].get("code") == 130 and str(done[0].get("words", "")).startswith("Interrupted"),
      f"the Processes panel says how the command ended, from its block, got {facts('processes').get('finished')}")
ownf = facts("own")
own = ownf.get("blocks") or []
kept = (work / "own.txt").read_text() if (work / "own.txt").exists() else ""
check(len(own) == 1 and own[0].get("height") == 3 * ownf.get("lineHeight", 22) and "check$ echo one; echo two" in kept and own[0].get("output") == "one\ntwo",
      f"with the person's own prompt kept, the command is on the prompt's line and is still a block, got {own} on {kept.splitlines()[:3]}")
e = (facts("ended").get("blocks") or [{}])[-1]
check(e.get("running") is False and e.get("failed") is True and e.get("code") == 130, f"Ctrl C ends it, with the code of a command ended that way, got {e}")
moved = facts("box-moved")
check(moved.get("prefix") == str(work / "moved"), f"after a command that changes the folder, the box carries the new folder, got {moved.get('prefix')!r}")
a = facts("again").get("blocks") or []
check(len(a) == 4 and a[-1].get("command") == "echo one; echo two" and a[-1].get("output") == "one\ntwo", f"running the first block again runs its command, got {[(b.get('command'), b.get('output')) for b in a]}")
off = facts("off")
check(off.get("blocks") == [], f"with blocks switched off in the settings, a shell's commands are not blocks, got {off.get('blocks')}")
log = [x for x in (work / "run.log").read_text().splitlines() + (work / "off.log").read_text().splitlines() + (work / "own.log").read_text().splitlines() if x.strip()]
check(not log, "the run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print(f"ok: a real {kind}'s commands are blocks on their own rows, a failed one marked with its exit code, each with its output and its command to read back, a running one until it ends, a block runs again, and none with blocks switched off in the settings")
PYEOF
