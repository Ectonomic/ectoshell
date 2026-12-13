#!/usr/bin/env bash
# Check: a web address in the terminal opens in the shell's own Browser panel. A real shell prints a line with the
# address of a page in a file, followed by a comma. Real pointer events go through the window, which is not shown.
# It fails unless: the address is not marked while Ctrl is not held; with Ctrl held it is underlined, without the
# comma, and the pointer is a hand; a plain press on it opens nothing; Ctrl and a press opens that page in the
# Browser panel and selects no text; and the terminal's menu offers Open in side pane, Open in your browser and Copy link on the address and not
# on other words. Uses no Claude Code and nothing from the network; the person's settings and clipboard are not
# touched. Needs the release build and python3. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
printf '<!doctype html><title>A page from a link</title><p>Here.</p>\n' > "$work/page.html"
sed "s|OUT|$work|g" "$here/links/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND"' \
   QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
address = f"file://{work}/page.html"
# (The pointer is first moved onto other words, and a frame drawn: a window that is never shown hands on a pointer's
# move only once a frame has been drawn since the last one.)
plain = facts("plain")
check(plain.get("url") == address and plain.get("hand") is False, f"without Ctrl the address under the pointer is marked and the pointer stays a text bar, got {plain.get('url')!r} hand {plain.get('hand')}")
check(facts("first-move").get("spans") == [], f"an address the pointer is not on is not underlined, got {facts('first-move').get('spans')}")
check(sum(s[2] for s in plain.get("spans") or []) == len(address), f"with the pointer on it, every one of its characters is underlined, got {plain.get('spans')} for {len(address)} characters")
h = facts("held")
spans = h.get("spans") or []
check(h.get("url") == address and h.get("hand") is True, f"with Ctrl held the address under the pointer is found, without the comma after it, and the pointer is a hand, got {h.get('url')!r} hand {h.get('hand')}")
check(facts("off").get("url") == "" and facts("off").get("hand") is False and facts("off").get("spans") == [], f"other words are no link, and the underline goes with the pointer, got {facts('off')}")
pp = facts("pressed-plain")
check(pp.get("browserUrl") == "" and pp.get("panel") != "browser", f"a plain press on the address opens nothing, got {pp.get('browserUrl')!r}")
o = facts("opened")
check(o.get("panel") == "browser" and o.get("browserUrl") == address and o.get("selection") == "", f"Ctrl and a press opens it in the Browser panel and selects nothing, got panel {o.get('panel')} url {o.get('browserUrl')!r} selection {o.get('selection')!r}")
page = facts("page")
check(page.get("address") == address and page.get("title") == "A page from a link", f"and the page loads there, got {page}")
check(facts("closed").get("browserUrl") == "", "the Browser panel closes again")
m = facts("menu")
names = [i["name"] for i in m.get("items", [])]
check(not any(m.get("cut", [True])), f"no row of it is cut short (the shortcut beside Open in side pane once cut it), got cut {m.get('cut')} in a menu {m.get('width')} wide")
check(names == ["Open in side pane", "Open in your browser", "Copy link", "Copy", "Paste"], f"the terminal's menu offers the address on it, got {names}")
mo = facts("menu-opened")
check(mo.get("panel") == "browser" and mo.get("browserUrl") == address, f"Open in side pane opens it in the Browser panel, got {mo.get('browserUrl')!r}")
out = facts("menu-outside")
check(out.get("openedOutside") == address and out.get("browserUrl") == "", f"Open in your browser hands the address to the person's own browser and opens no panel (a check opens nothing on the desktop), got {out.get('openedOutside')!r} with the panel on {out.get('browserUrl')!r}")
check([i["name"] for i in facts("menu-plain").get("items", [])] == ["Copy", "Paste"], f"on other words the menu offers no link, got {[i['name'] for i in facts('menu-plain').get('items', [])]}")
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a web address in the terminal is underlined while the pointer is on it and not otherwise, the pointer is a hand over it with Ctrl held, it opens in the shell's Browser panel with Ctrl and a press or from the menu, and a plain press and other words open nothing")
PYEOF
