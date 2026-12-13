#!/usr/bin/env bash
# Check: over the Browser panel the pointer has the shape the page gives it. The page is a file with a link, a
# field for words and plain ground; real pointer moves go through the window, which is not shown. It fails unless
# the pointer is a hand over the link, a text bar over the field and over the panel's own address, and an arrow
# over plain ground; and a press on the link, which asks for a new tab, opens its page in a new tab of the column and leaves the page as it was. Nothing is fetched from the network. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/page_pointer/steps.json" > "$work/steps.json"
(cd "$work" && ECTO_SETTINGS_FILE="$work/settings.ini" QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND"' ECTO_BROWSER="file://$here/page_pointer/page.html" \
   QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 60 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def pointer(name):
    try: return json.loads((work / f"{name}.json").read_text()).get("pointer")
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return None
got = {name: pointer(name) for name in ("link", "field", "ground", "address")}
want = {"link": "hand", "field": "text", "ground": "arrow", "address": "text"}
for name in want:
    if got[name] != want[name]:
        failures.append(f"over the page's {name} the pointer is {want[name]!r}, got {got[name]!r}")
try:
    opened = json.loads((work / "opened.json").read_text())
except Exception as e:
    opened = {}
pages = opened.get("pages") or []
if len(pages) != 1 or pages[0].get("title") != "The other page" or not str(pages[0].get("address", "")).endswith("/other.html"):
    failures.append(f"a link that asks for a new tab opens its page in a tab of its own, got {pages}")
if not str((opened.get("primary") or {}).get("address", "")).endswith("/page.html"):
    failures.append(f"and the page stays as it was, got {opened.get('primary')}")
if pages and opened.get("panel") != pages[0].get("key"):
    failures.append(f"and the new tab comes forward, got {opened.get('panel')}")
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: over the Browser panel the pointer is a hand on a link, a text bar on a field and on the address, and an arrow on plain ground; a link that asks for a new tab opens in a tab beside the page")
PYEOF
