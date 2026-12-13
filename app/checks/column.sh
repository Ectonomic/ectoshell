#!/usr/bin/env bash
# Check: the right column's tabs, its width and its address field, through the real window's own path with no window
# shown. Pointer events are sent to the window at the places of the tabs, their close marks and the seam, and keys
# reach the browser's page the way the desktop sends them. Inside the app's own terminal a stand-in for Claude Code
# (checks/column/client.py) opens a picture, a page, a chart and an edit. It fails unless: each tab closes and its
# neighbor shows; closing the last tab leaves the column open and empty; a closed Browser comes back when a page is opened again, a
# closed Processes when a command starts and from the search, Changes with another edit; a dragged tab lands where
# it was dropped and the order holds; a drag on the seam moves the column within its limits and a double press
# restores it; the fold is animated, and is not when the desktop has animations off; an address typed into the
# Browser's field loads that page (a port gets http, a bare domain gets https), Escape puts the page's own back, and
# keys typed into a field on the page arrive in the page. Nothing is fetched from the network: the pages come from
# files and from a server on this machine, and the browser is told to find no other name. Needs the release
# build, python3 and openssl. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
servers=()
cleanup() {
  # Only the two servers this script started.
  for pid in "${servers[@]:-}"; do [ -n "$pid" ] && kill "$pid" 2>/dev/null || true; done
  if [ -n "${KEEP:-}" ]; then cp "$work"/*.png "$KEEP"/ 2>/dev/null || true; mkdir -p "$KEEP/facts"; cp -r "$work/normal" "$work/still" "$KEEP/facts"/ 2>/dev/null || true; fi
  rm -rf "$work"
}
trap cleanup EXIT
port() { python3 -I -c "import socket; s=socket.socket(); s.bind(('127.0.0.1',0)); print(s.getsockname()[1])"; }
http_port=$(port); https_port=$(port)
openssl req -x509 -newkey rsa:2048 -nodes -subj /CN=example.test -days 1 -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
python3 -I -m http.server "$http_port" --bind 127.0.0.1 --directory "$here/column/pages/served" > /dev/null 2>&1 &
servers+=($!)
python3 -I "$here/column/serve_https.py" "$here/column/pages/served" "$https_port" "$work/cert.pem" "$work/key.pem" > /dev/null 2>&1 &
servers+=($!)
# The desktop's own animation setting, from a config folder of the check's own: the full speed, then none.
for mode in normal still; do
  mkdir -p "$work/config-$mode" "$work/site-$mode"
  printf '[KDE]\nAnimationDurationFactor=%s\n' "$([ $mode = still ] && echo 0 || echo 1)" > "$work/config-$mode/kdeglobals"
done
mkdir -p "$work/normal" "$work/still"
python3 -I "$here/column/steps.py" "$work/normal/steps.json" "$work/normal" "$here/column/client.py" "$here/column/pages" "$http_port"
STILL=1 python3 -I "$here/column/steps.py" "$work/still/steps.json" "$work/still" "$here/column/client.py" "$here/column/pages" "$http_port"
# The browser finds this machine's two servers and nothing else: every other name is not found.
flags="--host-resolver-rules=\"MAP example.test 127.0.0.1:$https_port, MAP * ~NOTFOUND, EXCLUDE localhost, EXCLUDE 127.0.0.1\" --ignore-certificate-errors"
for mode in normal still; do
  (cd "$work/site-$mode" && XDG_CONFIG_HOME="$work/config-$mode" QTWEBENGINE_CHROMIUM_FLAGS="$flags" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
    ECTO_SCRIPT="$work/$mode/steps.json" timeout 240 "$app" > "$work/$mode/app.log" 2>&1) || true
  # The picture files go beside the facts.
  cp "$work/$mode"/*.png "$work" 2>/dev/null || true
done
python3 -I - "$work" "$http_port" <<'PY'
import json, pathlib, sys
work = pathlib.Path(sys.argv[1]); port = sys.argv[2]
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(mode, name):
    path = work / mode / (name + ".json")
    if not path.exists():
        failures.append(f"no facts {name}")
        return {}
    return json.loads(path.read_text())
def f(name): return facts("normal", name)
RAIL = 248 + 1
start = f("start")
check(start.get("panels") == ["processes"] and start.get("width") == 559 and start.get("motionFactor") == 1, f"the column starts at its first width with Processes, got {start.get('panels')} {start.get('width')} {start.get('motionFactor')}")
opened = f("opened")
ALL = ["processes", "browser", "changes", "media", "chart"]
check(opened.get("panels") == ALL and opened.get("panel") == "chart", f"the client's page, picture, chart and edit must each open a tab, got {opened.get('panels')} showing {opened.get('panel')}")
hover = {t["key"]: t for t in f("hover").get("tabs", {}).get("tabs", [])}
check(hover.get("media", {}).get("closeShown") is True and hover.get("chart", {}).get("closeShown") is True and hover.get("browser", {}).get("closeShown") is False,
      f"a close mark shows on the tab under the pointer and on the open one only, got {[(k, t['closeShown']) for k, t in hover.items()]}")
c = f("closed-chart")
check(c.get("panels") == ALL[:4] and c.get("panel") == "media" and c.get("chart") is False and c.get("chartLive") is False, f"closing Chart (open, last) lets go of the chart and shows its neighbor Media, got {c.get('panels')} {c.get('panel')} {c.get('chartLive')}")
c = f("closed-media")
check(c.get("panels") == ["processes", "browser", "changes"] and c.get("panel") == "changes" and c.get("media") == 0, f"closing Media (open) empties it and shows its neighbor Changes, got {c.get('panels')} {c.get('panel')} {c.get('media')}")
c = f("closed-browser")
check(c.get("panels") == ["processes", "changes"] and c.get("panel") == "changes" and c.get("browserUrl") == "" and c.get("browserLive") is False, f"closing Browser lets go of its page and shows its neighbor Changes, got {c.get('panels')} {c.get('panel')} {c.get('browserLive')}")
c = f("closed-processes")
check(c.get("panels") == ["changes"] and c.get("panel") == "changes", f"closing Processes leaves Changes, got {c.get('panels')} {c.get('panel')}")
c = f("browser-back")
check(c.get("panels") == ["browser", "changes"] and c.get("panel") == "browser" and c.get("browserLive") is True, f"a closed Browser comes back when a page is opened again, got {c.get('panels')} {c.get('panel')}")
c = f("processes-by-command")
news = {t["key"]: t["news"] for t in c.get("tabs", {}).get("tabs", [])}
# (A command the person runs at the shell shows the panel; one Claude runs would only mark its tab.)
check(c.get("panels") == ["processes", "browser", "changes"] and c.get("panel") == "processes" and news.get("processes") is False, f"a closed Processes comes back and shows when the person runs a command, got {c.get('panels')} {news} {c.get('panel')}")
check(f("processes-closed-again").get("panels") == ["browser", "changes"], "Processes closes again")
c = f("processes-by-search")
check(c.get("panels") == ["processes", "browser", "changes"] and c.get("panel") == "processes", f"a closed Processes comes back and shows when the search picks it, got {c.get('panels')} {c.get('panel')}")
check(f("closed-changes").get("panels") == ["processes", "browser"], f"closing Changes hides it, got {f('closed-changes').get('panels')}")
check(f("changes-back").get("panels") == ["processes", "browser", "changes"], f"Changes comes back when Claude changes another file, got {f('changes-back').get('panels')}")
check(f("all-back").get("panels") == ALL, f"a picture, a chart and the rest bring their tabs back, got {f('all-back').get('panels')}")

# The address field.
def page(name): return facts("normal", name)
first = page("page-first")
check(first.get("address", "").endswith("/column/pages/a.html") and first.get("title") == "Page A", f"the page opened from file must show, got {first}")
check(page("http-pressed").get("editing") is True and page("http-pressed").get("chosen") == first.get("address"), f"a press must select the whole address, got {page('http-pressed').get('chosen')!r}")
check(page("http-typed").get("fieldText") == f"localhost:{port}/b.html", f"typing must replace the selected address, got {page('http-typed').get('fieldText')!r}")
went = page("http-went")
check(went.get("address") == f"http://localhost:{port}/b.html" and went.get("title") == "Page B (http)" and went.get("editing") is False, f"an address with a port must get http:// and load, got {went}")
check(f("http-went-column").get("browserUrl") == went.get("address"), "the window must note the page the person went to")
again = page("claude-again")
check(again.get("title") == "Page A" and again.get("address", "").endswith("/pages/a.html"), f"a page Claude opens after the person went elsewhere must load, got {again}")
https = page("https-went")
check(https.get("address") == "https://example.test/c.html" and https.get("title") == "Page C (https)", f"a bare domain must get https:// and load, got {https}")
refused = page("refused")
check(refused.get("refused") is True and refused.get("editing") is True and refused.get("address") == https.get("address"), f"text that is not an address must be refused and the page must stay, got {refused}")
for name in ("escaped", "escaped-again"):
    p = page(name)
    check(p.get("editing") is False and p.get("fieldText") == p.get("address") and p.get("refused") is False, f"Escape must put the page's own address back, got {p}")
check(page("page-a").get("title") == "Page A", f"the file address must load, got {page('page-a')}")
check(page("typed").get("title") == "Page A typed:hello world", f"keys typed into a field on the page must arrive there, got {page('typed').get('title')!r}")
check(page("pressed").get("title") == "Page A pressed:1", f"a button on the page must be pressed once, got {page('pressed').get('title')!r}")
check(page("linked").get("title") == "Page B (link)", f"a link on the page must lead there, got {page('linked').get('title')!r}")
check(page("back").get("title", "").startswith("Page A"), f"back must return to the page, got {page('back').get('title')!r}")
check(page("forward").get("title") == "Page B (link)", f"forward must go on, got {page('forward').get('title')!r}")

# The Media panel's cursor.
def media(name): return facts("normal", name)
check((media("media-fits").get("movable"), media("media-fits").get("cursor")) == (False, 0), f"a picture that fits must have the plain arrow, got {media('media-fits')}")
check((media("media-zoomed").get("movable"), media("media-zoomed").get("cursor")) == (True, 17), f"a larger picture must have an open hand, got {media('media-zoomed').get('cursor')}")
check(media("media-dragged").get("cursor") == 18, f"a picture being dragged must have a closed hand, got {media('media-dragged').get('cursor')}")
check(media("media-fitted").get("cursor") == 0, "back at fitting, the arrow")

# Tabs dragged.
d = f("dragging")
by_x = [t["key"] for t in sorted(d["tabs"]["tabs"], key=lambda t: t["x"])]
check(d["tabs"]["holding"] is True and d["tabs"]["dragFrom"] == 3 and d["tabs"]["dragTo"] == 1 and by_x == ["processes", "media", "browser", "changes", "chart"],
      f"while a tab is dragged the others must make room, got {by_x} {d['tabs']['dragTo']}")
check(f("dropped").get("panels") == ["processes", "media", "browser", "changes", "chart"], f"a tab dropped on the left must land there, got {f('dropped').get('panels')}")
check(f("dropped-right").get("panels") == ["media", "browser", "changes", "chart", "processes"], f"a tab dropped on the right must land there, got {f('dropped-right').get('panels')}")
check(f("order-holds").get("panels") == ["media", "browser", "changes", "chart", "processes"] and f("order-holds").get("panel") == "browser", f"the order must hold when a panel closes and comes back, got {f('order-holds').get('panels')}")

# The seam.
check(f("seam-hover").get("gripCursor") == 6, f"the seam must have the east-west resize cursor, got {f('seam-hover').get('gripCursor')}")
mid = f("seam-mid")
check(559 < mid.get("width", 0) <= 759, f"while the seam is dragged the column must be widening, got {mid.get('width')}")
wide = f("seam-wider")
check(wide.get("width") == 759 and wide.get("termWidth") == wide.get("viewWidth") - 759 - 1 and wide.get("windowMinimum") == 320 + RAIL + 759 + 1, f"the column must follow the drag and the window's least width must follow it, got {wide.get('width')} {wide.get('termWidth')} {wide.get('windowMinimum')}")
most = f("seam-most")
# The most is worked out from the window the check started with, not from what the app reports: a column that took more
# would make the window grow to hold it, and the app's own figure would grow with it.
check(most.get("width") == start["viewWidth"] - 321 and most.get("viewWidth") == start["viewWidth"] and most.get("wanted") == most.get("width") and most.get("termWidth") >= 320,
      f"a drag far to the left must stop where the terminal keeps 320 pixels, got {most.get('width')} of {start['viewWidth'] - 321} (window {most.get('viewWidth')}), wanted {most.get('wanted')}")
least = f("seam-least")
check(least.get("width") == 360 and least.get("wanted") >= 360, f"a drag far to the right must stop at the least width, got {least.get('width')}")
check(f("seam-double").get("width") == 559 and f("seam-double").get("wanted") == 559, f"a double press on the seam must restore the first width, got {f('seam-double').get('width')}")
narrow = f("narrow-window")
# The window made wider or narrower scales the column, and the terminal keeps its width.
before = f("seam-double")
wider = f("wider-window")
check(wider.get("width") == 759 and wider.get("termWidth") == before.get("termWidth"), f"a window made 200 pixels wider must give them to the column and leave the terminal's width alone, got column {wider.get('width')} terminal {wider.get('termWidth')} (was {before.get('termWidth')})")
check(f("window-back").get("width") == 559 and f("window-back").get("termWidth") == before.get("termWidth"), f"made narrower again the column gives them back, got {f('window-back').get('width')} {f('window-back').get('termWidth')}")
check(narrow.get("width") == 360 and narrow.get("termWidth") == narrow.get("viewWidth") - 361 and narrow.get("windowMinimum") <= 1000, f"a window too narrow for both must bring the column to its least width before the terminal gives any, got column {narrow.get('width')} terminal {narrow.get('termWidth')}")
check(f("wide-window").get("width") == 559 and f("wide-window").get("termWidth") == before.get("termWidth"), f"a wide window must give the terminal and the column back their widths, got {f('wide-window').get('width')} {f('wide-window').get('termWidth')}")

# The fold.
a, b, done = f("furl-a"), f("furl-b"), f("furled")
check(0 < a["unfurl"] < 1 or 0 < b["unfurl"] < 1, f"the fold must be read on its way, got {a['unfurl']} then {b['unfurl']}")
check(a["unfurl"] >= b["unfurl"] and done["unfurl"] == 0 and done["shown"] is False and done["termWidth"] == done["viewWidth"], f"the fold must go one way to closed, got {a['unfurl']} {b['unfurl']} {done['unfurl']} {done['termWidth']}")
check(a["termWidth"] > f("unfurled")["termWidth"] and a["termWidth"] <= done["termWidth"], "the terminal's column must grow into the room as it goes")
a2, b2, open_ = f("unfurl-a"), f("unfurl-b"), f("unfurled")
check(0 < a2["unfurl"] < 1 or 0 < b2["unfurl"] < 1, f"the unfold must be read on its way, got {a2['unfurl']} then {b2['unfurl']}")
check(a2["unfurl"] <= b2["unfurl"] and open_["unfurl"] == 1 and open_["width"] == 559, f"the unfold must go one way to open, got {a2['unfurl']} {b2['unfurl']} {open_['unfurl']}")
# And not at all when the desktop has animations off.
s1, s2, s3, s4 = facts("still", "still-folded-now"), facts("still", "still-folded"), facts("still", "still-open-now"), facts("still", "still-open")
check(s1.get("motionFactor") == 0 and s1.get("unfurl") == 0 and s3.get("unfurl") == 1, f"with animations off the column must fold and unfold at once, got {s1.get('unfurl')} {s3.get('unfurl')} (factor {s1.get('motionFactor')})")

# Closing every tab.
closed = f("all-closed")
check(closed.get("panels") == [] and closed.get("columnOpen") is True and closed.get("panel") == "" and closed.get("emptyNote") is True, f"closing the last tab must leave the column open and empty, with its note, got {closed.get('panels')} open {closed.get('columnOpen')} panel {closed.get('panel')!r} note {closed.get('emptyNote')}")
back = f("reopened-empty")
check(back.get("columnOpen") is True and back.get("panels") == [] and back.get("emptyNote") is True, f"the column folded and opened again with every tab closed must still be empty, got {back.get('panels')}")

# The app prints nothing of its own, and the desktop's setting is read, never written.
# (The check starts the app with browser flags of its own. Qt's notice that it allowed every origin to its debugging
# port, a line naming remote-allow-origins, is a fault: the app names the one origin itself whatever flags it is given.)
for mode in ("normal", "still"):
    log = [l for l in (work / mode / "app.log").read_text().splitlines() if l.strip() and "GBM is not supported with the current configuration" not in l
           and not l.startswith("DevTools listening on ") and "mime_util_xdg.cc" not in l]
    check(not log, f"the app ({mode}) printed messages: " + " | ".join(log[:5]))
    kde = (work / f"config-{mode}" / "kdeglobals").read_text()
    check(kde == f"[KDE]\nAnimationDurationFactor={0 if mode == 'still' else 1}\n", f"the desktop's own settings file must be left as it was, got {kde!r}")
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: tabs close (neighbor shows, the last leaves the column open and empty) and come back with news, a dragged tab lands where it was dropped, the seam drags within its limits and a double press restores it, a wider or narrower window scales the column and leaves the terminal its width, the column folds in steps and not when animations are off, and the address field goes where it is told while the page takes keys")
PY
