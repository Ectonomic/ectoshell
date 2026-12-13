#!/usr/bin/env bash
# Check: a page in the Browser panel may put words on the clipboard when the person presses its own Copy button, as
# in any browser, and may not read the clipboard by itself. The page is a file; a real press goes through the
# window, which is not shown. The page only asks what it is allowed: nothing is written to the desktop's clipboard
# and nothing is read from it. It fails unless writing is granted and reading is not. Nothing is fetched from the
# network. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/page_copy/steps.json" > "$work/steps.json"
mkdir -p "$work/home"
(cd "$work" && HOME="$work/home" HISTFILE= ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini" QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND"' \
   ECTO_BROWSER="file://$here/page_copy/page.html" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 60 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
try: title = json.loads((work / "asked.json").read_text()).get("title", "")
except Exception as e: title = ""; failures.append(f"nothing was written ({e})")
if "api:true" not in title: failures.append(f"the page has the clipboard to write to, got {title!r}")
if "write:granted" not in title: failures.append(f"the page may put words on the clipboard, got {title!r}")
if "read:granted" in title or "read:" not in title: failures.append(f"the page may not read the clipboard by itself, got {title!r}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
if log: failures.append("the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a page may put words on the clipboard from its own Copy button and may not read the clipboard by itself")
PYEOF
