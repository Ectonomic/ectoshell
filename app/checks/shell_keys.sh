#!/usr/bin/env bash
# Check: Konsole's keys for its tabs. Shift Left and Right, pressed through the real window, show the previous and
# the next shell. It fails unless: with two shells and an empty writing box they go back and forth; with words in
# the box they choose letters there and the shell stays; while a program has the terminal they still go to the
# other shell; and with one shell they show nothing else. Shows no window and uses no Claude Code. Needs the release
# build, bash and python3. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.png "$KEEP"/ 2>/dev/null; }; rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/shell_keys/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PY'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def at(name):
    f = facts(name)
    return (f.get("rows"), f.get("at"))
check(at("two") == (2, 1), f"a new shell is the second and shows, got {at('two')}")
check(at("left") == (2, 0), f"Shift Left in an empty box shows the previous shell, got {at('left')}")
check(at("right") == (2, 1), f"Shift Right shows the next shell, got {at('right')}")
check(at("words") == (2, 1), f"with words in the box Shift Left stays in the shell, got {at('words')}")
check(facts("words-box").get("selected") is True, f"with words in the box Shift Left chooses a letter, got {facts('words-box').get('selected')!r}")
check(facts("running-box").get("termKeys") is True, f"while cat runs the terminal has the keys, got {facts('running-box').get('termKeys')!r}")
check(at("running") == (2, 0), f"while a program has the terminal Shift Left still shows the previous shell, got {at('running')}")
check(at("one") == (1, 0) and at("one-after") == (1, 0), f"with one shell Shift Left shows nothing else, got {at('one')} then {at('one-after')}")
log = [l for l in (work / "app.log").read_text().splitlines() if l.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: Shift Left and Right show the previous and the next shell from an empty box and from the terminal, choose letters in a box with words, and do nothing else with one shell")
PY
