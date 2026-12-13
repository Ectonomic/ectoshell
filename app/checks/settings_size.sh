#!/usr/bin/env bash
# Check: the settings window remembers its size. The app runs twice on one settings file of the check's own. In the first
# run the window opens at its first size, is made another size, closed and opened again, then made a third size and closed. It
# fails unless it opens at the size it was left at in the same run, and in the second run at the size it was left at in
# the first. (Its place is the desktop's to choose on Wayland and is not kept.) Uses no Claude Code; the person's settings
# are not touched. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home" "$work/folder"
for run in first second; do
  sed "s|OUT|$work|g" "$here/settings_size/$run.json" > "$work/$run.steps.json"
  (cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
     ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/$run.steps.json" timeout 60 "$app" > "$work/$run.log" 2>&1) || true
done
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def size(name):
    try: return json.loads((work / f"{name}.json").read_text()).get("window")
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return None
d = size("a-default")
check(d and d[0] == 520, f"the first time the window opens at its own size, got {d}")
check(size("a-reopened") == [700, 430], f"closed and opened again it keeps the size it was left at, got {size('a-reopened')}")
check(size("b-opened") == [610, 500], f"in the next run it opens at the size it was left at, got {size('b-opened')}")
log = [l for f in ("first", "second") for l in (work / f"{f}.log").read_text().splitlines() if l.strip()]
check(not log, "the runs printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the settings window opens at the size it was left at, again in the same run and in the next one")
PYEOF
