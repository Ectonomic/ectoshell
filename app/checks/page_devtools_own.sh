#!/usr/bin/env bash
# Check: the Browser panel's inspector works with nothing more installed. Qt WebEngine keeps the inspector's pages in a
# file that many systems leave out unless a package of its own is installed; an installed Ectoshell brings its own copy
# (tools/fetch_inspector.sh, tools/package.sh) and points the browser at it. The app is copied into a folder laid out as an
# install is (bin/ and share/ectoshell/inspector/qt-<series>/), started with no window shown on a page served from this
# machine, and F12 is pressed. It fails unless the inspector's own pages load there ("DevTools" in its view's title, no
# note). Two more runs prove the boundary on a system without the inspector's package: with no copy beside the app, and
# with a copy kept for another Qt only, the window says the files were not found and loads nothing. On a system that has
# the package those two runs must load the system's own. The folder of links the app makes is in the check's own home.
# Needs the release build, python3, qtpaths6 and the fetched file (tools/fetch_inspector.sh).
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
series=$(qtpaths6 --qt-version | cut -d. -f1,2)
system=$(qtpaths6 --query QT_INSTALL_DATA)/resources
file=$here/../../vendor/inspector/qt-$series/qtwebengine_devtools_resources.pak
[ -f "$file" ] || { echo "fetch first: tools/fetch_inspector.sh (no inspector file for Qt $series in vendor/inspector)"; exit 2; }
built=$app
mkdir -p "$work/served"
cp "$here/page_devtools/served/page.html" "$work/served/page.html"
serve "$work/served"
arm() {
  # arm <name> <the series folder the copy is put in, or "" for no copy>
  mkdir -p "$work/$1/bin"
  cp "$built" "$(dirname "$built")/ectoshell-statusline" "$work/$1/bin/"
  if [ -n "$2" ]; then mkdir -p "$work/$1/share/ectoshell/inspector/qt-$2"; cp "$file" "$work/$1/share/ectoshell/inspector/qt-$2/"; fi
  app=$work/$1/bin/ectoshell
  rm -rf "$work/home/.cache"
  page_run "$here/page_devtools_own/steps.json" "http://127.0.0.1:$port/page.html"
  cp "$work/app.log" "$work/$1.log"; mv "$work/tools.json" "$work/$1.json" 2>/dev/null || true
  ls -l "$work/home/.cache/ectoshell/webengine-resources" > "$work/$1.links" 2>/dev/null || : > "$work/$1.links"
}
arm own "$series"
arm none ""
arm other 9.99
python3 -I - "$work" "$system" <<'PYEOF'
import json, sys, pathlib
work, system = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def tools(name):
    try: return json.loads((work / f"{name}.json").read_text()).get("browser", {})
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
has_system = (system / "qtwebengine_devtools_resources.pak").exists()
own = tools("own")
check(own.get("state") == "loaded" and own.get("note") is False and "DevTools" in str(own.get("toolsTitle", "")),
      f"installed with its own copy, the inspector's pages load: got state {own.get('state')!r}, note {own.get('note')}, title {own.get('toolsTitle')!r}")
links = (work / "own.links").read_text()
if not has_system:
    check("qtwebengine_devtools_resources.pak ->" in links and "qtwebengine_resources.pak ->" in links, f"the app made its folder of links to the system's files and its copy, got {links!r}")
for name, why in (("none", "with no copy beside the app"), ("other", "with a copy for another Qt only")):
    t = tools(name)
    if has_system:
        check(t.get("state") == "loaded", f"{why}, the system's own inspector loads, got {t.get('state')!r}")
    else:
        check(t.get("state") == "missing" and t.get("note") is True, f"{why}, on a system without the inspector the window says so and loads nothing, got state {t.get('state')!r} note {t.get('note')}")
        check((work / f"{name}.links").read_text() == "", f"{why}, no folder of links is made")
for name in ("own", "none", "other"):
    log = [x for x in (work / f"{name}.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")
           and "Fontconfig error: Cannot load default config file" not in x
           and "rejected by interface blink.mojom.Widget" not in x]  # the engine's own notices, as checks/page_devtools.sh leaves out
    check(not log, f"run {name} printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: an installed Ectoshell opens the browser's inspector from its own copy" + (" (this system has the inspector's package, so the runs without a copy used the system's)" if has_system else "; with no copy, or one for another Qt, the window says the files were not found"))
PYEOF
