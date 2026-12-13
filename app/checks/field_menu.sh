#!/usr/bin/env bash
# Check: the secondary button in the Browser panel's address field opens the window's menu with Cut, Copy, Paste and
# Select all, as the writing box's does. A real secondary press goes through the window, which is not shown. It
# fails unless: the menu opens with those four rows, Cut and Copy off while nothing is selected; Select all selects
# the whole address and the keyboard is back in the field; and a second press, with the address selected, offers
# Cut and Copy. Nothing is cut, copied or pasted, so the desktop's clipboard is neither read into the field nor
# written. Escape on the open menu closes it without a choice and leaves the address still being edited and selected, and
# a later loss of focus deselects it (the menu's hold on the field is let go). The page is a file; nothing is fetched from the network. Needs the release build and python3.
# PANEL_MODE=window runs the same steps with the page in the window's own scene.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
if [ -n "${PANEL_MODE:-}" ]; then
  sed "s|OUT|$work|g; 2i { \"panelMode\": \"$PANEL_MODE\", \"wait\": 500 }," "$here/field_menu/steps.json" > "$work/steps.json"
else
  sed "s|OUT|$work|g" "$here/field_menu/steps.json" > "$work/steps.json"
fi
mkdir -p "$work/home"
(cd "$work" && HOME="$work/home" HISTFILE= ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini" QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND"' \
   ECTO_BROWSER="file://$here/field_menu/page.html" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 60 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def rows(m): return {i["key"]: i for i in m.get("items", [])}
m = facts("menu"); r = rows(m)
if not (m.get("open") is True and [i["name"] for i in m.get("items", [])] == ["Cut", "Copy", "Paste", "Select all"]): failures.append(f"the secondary button must open Cut, Copy, Paste, Select all, got {m}")
elif not (r["cut"]["off"] and r["copy"]["off"] and not r["all"]["off"]): failures.append(f"with nothing selected Cut and Copy are off and Select all is on, got {m.get('items')}")
if facts("asked").get("fieldSelected") != "": failures.append("the press itself must select nothing")
c = facts("chosen")
if facts("menu-after").get("open") is not False: failures.append("the menu must close once something is chosen")
if not (c.get("fieldText") and c.get("fieldSelected") == c.get("fieldText") and c.get("editing") is True): failures.append(f"Select all must select the whole address and give the keyboard back to the field, got {c}")
r2 = rows(facts("menu-selected"))
if not (r2 and not r2["cut"]["off"] and not r2["copy"]["off"]): failures.append(f"with the address selected Cut and Copy are on, and the selection is kept while the menu is open, got {r2}")
so = facts("selected-open")
if not (so.get("fieldMenuOpen") is True and so.get("editing") is True and so.get("fieldSelected")): failures.append(f"while the menu is open the field keeps its selection and its menu hold, got {so}")
me, es = facts("menu-escaped"), facts("escaped")
if me.get("open") is not False: failures.append("Escape on the open menu closes it")
if not (es.get("editing") is True and es.get("fieldSelected") == es.get("fieldText") and es.get("fieldText")): failures.append(f"after Escape on the menu the address is still being edited and still selected, got {es}")
if es.get("fieldMenuOpen") is not False: failures.append(f"after Escape on the menu the field lets go of the menu, got menuOpen {es.get('fieldMenuOpen')}")
de = facts("deselected")
if not (de.get("editing") is False and de.get("fieldSelected") == "" and de.get("fieldMenuOpen") is False): failures.append(f"a later loss of focus deselects the address, got {de}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
if log: failures.append("the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the address field's secondary button opens Cut, Copy, Paste and Select all, and the selection is kept while the menu is open")
PYEOF
