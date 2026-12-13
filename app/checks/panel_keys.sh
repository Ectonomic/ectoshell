#!/usr/bin/env bash
# Check: the keyboard is never in a panel that is not showing. A Browser panel on a page that writes the keys it gets into
# its title, and a Media panel with two pictures, are opened in a window that is never shown. The column's showing panel is
# changed by a real press on a tab, by Claude's media_show, by a tab's close mark and by the plus's menu, and real key events
# go through the window each time. It fails unless the keyboard goes with the showing panel when it was in the panel that
# left (Browser to Media and Media to Browser, by a press and by media_show; the Media tab closed while it shows; a panel added
# from the plus), goes to the shell when the panel that comes takes no keys, and stays in the shell when it was there; and
# unless the page that is not showing is given no key (its title says every key it got). Needs the release build and python3.
# PANEL_MODE=window runs it with the page in the window's own scene.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
python3 -I "$here/panel_keys/steps.py" "$work" "$work/steps.in.json"
page_run "$work/steps.in.json" "file://$here/panel_keys/keys.html"
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def look(name, panel, keys, title, at=None):
    column, media, page = facts(f"{name}-column"), facts(f"{name}-media"), facts(f"{name}-page")
    check(column.get("panel") == panel, f"{name}: the {panel} panel shows, got {column.get('panel')!r}")
    check(column.get("keysIn") == keys, f"{name}: the keyboard is in the {keys}, got {column.get('keysIn')!r}")
    check(page.get("title") == f"keys:{title}".rstrip(":") or page.get("title") == f"keys:{title}", f"{name}: the Browser page has been given the keys {title!r} and no others, its title says {page.get('title')!r}")
    if at is not None:
        check(media.get("at") == at, f"{name}: the Media panel shows item {at}, got {media.get('at')}")
look("page", "browser", "browser", "a")
look("shown", "media", "media", "a", 1)
look("left", "media", "media", "a", 0)
look("to-browser", "browser", "browser", "a")
look("browser-key", "browser", "browser", "a,b")
look("to-media", "media", "media", "a,b", 0)
look("right", "media", "media", "a,b", 1)
look("closed-media", "browser", "browser", "a,b")
look("closed-media-key", "browser", "browser", "a,b,c")
look("to-processes", "processes", "shell", "a,b,c")
look("shell-then-media", "media", "shell", "a,b,c", 0)
look("shell-key", "media", "shell", "a,b,c", 0)
look("page-again", "browser", "browser", "a,b,c")
look("chart-added", "chart", "chart", "a,b,c")
look("chart-key", "chart", "chart", "a,b,c")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and "mime.cache" not in x and not x.startswith("DevTools listening on ")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the keyboard goes with the panel that shows, goes to the shell when that panel takes no keys, stays in the shell, and the page that does not show is given no key")
PYEOF
