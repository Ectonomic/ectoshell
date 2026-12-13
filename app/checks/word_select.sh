#!/usr/bin/env bash
# Check: a double click in the terminal selects the word under the pointer and a triple click the line, through the real
# window with no window shown. Qt delivers the second click of a double click as a press and then a double click event,
# and the driver sends the same (`wordClicks`). A shell prints a line holding a path, an address with a port and a word
# in brackets. It fails unless a double click on the path takes the whole path (letters, digits and `_ - . / ~ : @ % + =
# ? & #` belong to a word), one on the address takes it with its port, one inside brackets takes the word without the
# brackets, one on the last word takes just it, a triple click takes the whole line, and a single click selects nothing.
# Uses no Claude Code; the person's settings are not touched. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/word_select/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def read(name):
    try: return (work / f"{name}.txt").read_text().rstrip("\n")
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return None
check(read("path") == "alpha-beta/gamma.txt", f"a double click on a path takes the whole path, got {read('path')!r}")
check(read("address") == "user@host:8080", f"a double click on an address takes it with its port, got {read('address')!r}")
check(read("paren") == "paren", f"a double click inside brackets takes the word without them, got {read('paren')!r}")
check(read("end") == "end", f"a double click on the last word takes that word, got {read('end')!r}")
check(read("line") == "W1 alpha-beta/gamma.txt user@host:8080 (paren) end", f"a triple click takes the whole line, got {read('line')!r}")
check(read("single") == "", f"a single click selects nothing, got {read('single')!r}")
log = [l for l in (work / "run.log").read_text().splitlines() if l.strip()]
check(not log, "the run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a double click selects the word (a path and an address whole, brackets left out), a triple click the line, and a single click nothing")
PYEOF
