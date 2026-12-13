#!/usr/bin/env bash
# Check: the session bar. A real shell is started in a folder git keeps, whose branch follows a branch of a remote
# (a folder of the check's own) and is two commits ahead of it. It fails unless the bar names the folder and the
# branch and says two commits are waiting for push; after the shell switches to a new branch that follows nothing,
# the bar names that branch and counts no commits; and after the shell moves to a folder git does not keep, the
# bar names that folder and no branch. Git is run with a name and an address of the check's own, and a home folder
# of its own, so the person's git setup is neither read nor changed. Uses no Claude Code. Needs the release build,
# git and python3. Set KEEP=<folder> to keep the window's picture.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
mkdir -p "$work/home" "$work/site" "$work/plain"
export HOME="$work/home" GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=check GIT_AUTHOR_EMAIL=check@example.invalid GIT_COMMITTER_NAME=check GIT_COMMITTER_EMAIL=check@example.invalid
git init -q --bare "$work/remote.git"
(cd "$work/site" && git init -q -b main && echo one > a.txt && git add a.txt && git commit -q -m one && git remote add origin "$work/remote.git" && git push -q -u origin main \
   && echo two >> a.txt && git commit -q -am two && echo three >> a.txt && git commit -q -am three)
sed "s|OUT|$work|g" "$here/session_bar/steps.json" > "$work/steps.json"
(cd "$work/site" && HISTFILE= LC_ALL=C.UTF-8 ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
s = facts("start")
check(str(s.get("folder", "")).endswith("/site") and s.get("branch") == "main" and s.get("push") == 2,
      f"the bar names the folder and the branch and counts the two commits the remote does not have, got {s}")
side = facts("side")
# (A count that is not known is -1, and the bar shows a count only above none.)
check(side.get("branch") == "side" and side.get("push", 1) <= 0, f"a new branch that follows nothing is named, with no commits counted, got {side}")
plain = facts("plain")
check(str(plain.get("folder", "")).endswith("/plain") and plain.get("branch") == "" and plain.get("push", 1) <= 0, f"a folder git does not keep is named, with no branch, got {plain}")
log = [x for x in (work / "run.log").read_text().splitlines() if x.strip()]
check(not log, "the run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the session bar names the shell's folder and branch, counts the commits waiting for push against the branch it follows, and follows the shell to another branch and another folder")
PYEOF
