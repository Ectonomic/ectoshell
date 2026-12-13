#!/usr/bin/env bash
# Check: the text cursor in the Browser panel's address field blinks at the desktop's own rate, as the writing box's
# does (one part, Caret.qml, draws both). A real press through the window, which is not shown, puts the keyboard in
# the address; the cursor is then watched for two and a half seconds. It fails unless the field is being edited and
# its cursor turned between lit and not at least twice (or the desktop has blinking off, when it must not turn).
# The page is a file; nothing is fetched from the network. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/address_caret/steps.json" > "$work/steps.json"
mkdir -p "$work/home"
(cd "$work" && HOME="$work/home" HISTFILE= ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini" QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND"' \
   ECTO_BROWSER="file://$here/address_caret/page.html" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 60 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
try: got = json.loads((work / "caret.json").read_text())
except Exception as e: got = {}; failures.append(f"nothing was written ({e})")
flash, turns = got.get("caretFlash"), got.get("caretTurns")
if got.get("editing") is not True: failures.append(f"the press must put the keyboard in the address, got {got}")
if not isinstance(flash, int) or not isinstance(turns, int): failures.append(f"the field must say how its cursor blinked, got {got}")
elif flash > 0 and turns < 2: failures.append(f"the cursor must blink (a whole blink takes {flash} ms), turned {turns} times in 2.6 s")
elif flash <= 0 and turns > 0: failures.append(f"with blinking off on the desktop the cursor must stay lit, turned {turns} times")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
if log: failures.append("the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the address field's cursor blinks at the desktop's rate")
PYEOF
