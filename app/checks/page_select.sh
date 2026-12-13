#!/usr/bin/env bash
# Check: a page's drop-down lists (`<select>`) are drawn by the window's own menu, since the browser's own pop-up
# does not appear on a Wayland window in Qt 6.11. The page is a file of the check's own with a
# plain list, one with groups and an option switched off, one of 200 options, one inside a frame of the page's own
# origin, one in a frame from another origin (localhost, where the page is 127.0.0.1), a box of rows (`multiple`) and a button whose
# script prints a look-alike of the panel's own console message. Real presses and keys go through the window, which is
# not shown. It fails unless: a press on a list opens the window's menu with the options as rows, an optgroup's label
# as a heading that cannot be chosen, an option switched off off, the keys on the chosen option, its left edge on
# the list's, its top at the list's foot and at least as wide as the list (also at another zoom); a choice sets the
# list and the page gets `input` then `change` once each, and the same option again sends nothing; Escape leaves the
# list as it was and sends nothing; the keyboard is back with the page after the menu closes, and Space, Alt+Down,
# Alt+Up, F4 and Enter each open the menu; the long list's menu is no taller than its cap and the arrow keys, End and
# typing move over it keeping the row in view; a list in a frame of the page's origin opens its menu at the right
# place and its choice lands in that frame; a `multiple` list and a list in a frame from another origin open no
# menu; a page's own console message that is like the panel's but has no token opens nothing; and the app prints
# nothing. Nothing is fetched from the network. Needs the release build and python3. PANEL_MODE=window runs the
# same steps with the page in the window's own scene. Set KEEP=<folder> to keep the facts.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
server=""
cleanup() {
  [ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.json "$KEEP"/ 2>/dev/null; }
  # Only the server this script started.
  [ -n "$server" ] && kill "$server" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT
# The page comes from a server on this machine, as 127.0.0.1, and the page in its frame from another origin from the
# same server as localhost (a file page is not allowed to frame a page of a server on this machine).
port=$(python3 -I -c "import socket; s=socket.socket(); s.bind(('127.0.0.1',0)); print(s.getsockname()[1])")
mkdir -p "$work/served"
cp "$here/page_select/inner.html" "$work/served/"
sed "s|PORT|$port|" "$here/page_select/page.html" > "$work/served/page.html"
python3 -I -m http.server "$port" --bind 127.0.0.1 --directory "$work/served" > /dev/null 2>&1 &
server=$!
if [ -n "${PANEL_MODE:-}" ]; then
  sed "s|OUT|$work|g; 2i { \"panelMode\": \"$PANEL_MODE\", \"wait\": 500 }," "$here/page_select/steps.json" > "$work/steps.json"
else
  sed "s|OUT|$work|g" "$here/page_select/steps.json" > "$work/steps.json"
fi
mkdir -p "$work/home"
(cd "$work" && HOME="$work/home" HISTFILE= ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini" \
   QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND, EXCLUDE localhost, EXCLUDE 127.0.0.1"' ECTO_BROWSER="http://127.0.0.1:$port/page.html" \
   QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def names(m): return [i["heading"] if "heading" in i else i.get("name") for i in m.get("items", [])]
def keys(m): return [i.get("key") for i in m.get("items", []) if "heading" not in i]
def row(m):
    items = m.get("items", []); at = m.get("at", -1)
    return items[at] if 0 <= at < len(items) else {}
def title(name): return facts(name).get("title")
def near(a, b): return all(abs(x - y) < 1.5 for x, y in zip(a, b)) and len(a) == len(b) == 2
page = facts("start-page")
web = page.get("webAt", [0, 0])
def under(m, left, foot):
    # Where the menu was asked for: the window's place of the page, the page's place in the panel, and the list's
    # own left edge and foot (CSS pixels the page file lays out with, times the zoom).
    zoom = m.get("zoom", 1)
    panel = m.get("panelAt") or [0, 0]
    return [panel[0] + web[0] + left * zoom, panel[1] + web[1] + foot * zoom]

# A plain list.
p = facts("plain-open")
check(p.get("open") is True, "a press on a drop-down list opens the window's menu")
check(names(p) == ["Red", "Green", "Blue"] and keys(p) == ["0", "1", "2"], f"the options are the menu's rows, in order, got {names(p)}")
check(p.get("at") == 1, f"the keys start on the option now chosen, got {p.get('at')}")
check(near(p.get("asked", [0, 0]), under(p, 20, 52)), f"its left edge is on the list's and its top at the list's foot (20, 52 in the page), got {p.get('asked')} for the page's place {p.get('panelAt')} and {web}")
# It hangs from the select: the desktop is asked for the select's own box (as wide as the list, its foot where the menu starts), so the
# menu turns over and opens above the select where there is no room below it, and never over it.
hang, ask = p.get("hangs", [0, 0, 0, 0]), p.get("placement") or {}
check(hang[3] > 10 and abs(hang[2] - 240 * p.get("zoom", 1)) < 1.5 and near([hang[0], hang[1] + hang[3]], p.get("asked", [0, 0])) and all(abs(x - y) <= 1 for x, y in zip(ask.get("rect", [0, 0, 0, 0]), hang)) and ask.get("anchor") == 10 and ask.get("gravity") == 12 and ask.get("adjustment") == 11,
      f"the menu hangs from the select: its box is asked of the desktop, anchored at its bottom left, the menu under its foot, got {hang} and {ask} for {p.get('asked')}")
check(p.get("width", 0) >= 240 and p.get("least") == 240, f"it is at least as wide as the list (240), got {p.get('width')}")
check(p.get("keyboardIn") is True and p.get("popup") is True, "the menu is the app's pop-up and has the keyboard")
check(title("plain-chosen") == "got:plain-input:Blue|plain-change:Blue", f"a choice sets the list and the page gets input then change, once each, got {title('plain-chosen')!r}")
check(facts("plain-closed").get("open") is False, "a choice closes the menu")
s = facts("key-space")
check(s.get("open") is True and s.get("at") == 2, f"the keyboard is back with the page after a choice: Space opens the menu again with the keys on the new choice, got open {s.get('open')} at {s.get('at')}")
check(near(s.get("asked", [0, 0]), under(s, 20, 52)), f"opened with the keyboard it is under the list too, got {s.get('asked')}")
check(title("plain-escaped") == "got:plain-input:Blue|plain-change:Blue" and facts("plain-escaped-menu").get("open") is False, f"Escape closes the menu and the list is as it was, with nothing sent, got {title('plain-escaped')!r}")
for name, what in (("key-altdown", "Alt+Down"), ("key-altup", "Alt+Up"), ("key-f4", "F4"), ("key-enter", "Enter")):
    check(facts(name).get("open") is True, f"{what} on the list opens the menu")

# Groups and an option switched off.
g = facts("groups-open")
check(names(g) == ["None", "Fruit", "Apple", "Banana", "Cherry", "Roots", "Beet", "Carrot"], f"an optgroup's label is a heading before its options, got {names(g)}")
check([i["heading"] for i in g.get("items", []) if "heading" in i] == ["Fruit", "Roots"], "the labels are headings that are not rows to choose")
check([i["name"] for i in g.get("items", []) if i.get("off")] == ["Banana"], "the option switched off is off, and no other")
check(g.get("at") == 7 and row(g).get("name") == "Carrot", f"the keys start on the chosen option under its heading, got {g.get('at')}")
check(near(g.get("asked", [0, 0]), under(g, 20, 112)), f"placed under that list (foot at 112), got {g.get('asked')}")
check(title("groups-same") == "got:plain-input:Blue|plain-change:Blue", f"choosing the option already chosen sends nothing, got {title('groups-same')!r}")
check(title("groups-chosen") == "got:plain-input:Blue|plain-change:Blue|groups-input:Cherry|groups-change:Cherry", f"a choice among groups sets that option (the keyboard came back for the Space that opened it again), got {title('groups-chosen')!r}")

# A long list.
lo = facts("long-open")
check(lo.get("rows") == 200 and len(lo.get("items", [])) == 200, f"every option is a row, got {lo.get('rows')}")
check(lo.get("screenHeight", 0) > 0 and lo.get("cap") == int(lo.get("screenHeight", 0) * 0.6), f"its cap is 60 percent of the screen's room, got {lo.get('cap')} of {lo.get('screenHeight')}")
check(lo.get("height") == lo.get("cap") and lo.get("scrolls") is True, f"the long list's menu is as tall as its cap and scrolls, got {lo.get('height')} of {lo.get('cap')}")
check(near(lo.get("asked", [0, 0]), under(lo, 20, 172)), f"placed under the long list, got {lo.get('asked')}")
check(lo.get("at") == 0 and lo.get("atShows") is True, f"it starts on the chosen option, in view, got {lo.get('at')}")
ld = facts("long-down")
check(ld.get("at") == 2 and ld.get("atShows") is True, f"the arrow keys move over it, got {ld.get('at')}")
le = facts("long-end")
check(le.get("at") == 199 and le.get("atShows") is True and le.get("scroll") == le.get("content", 0) - le.get("view", 0) and le.get("height") <= le.get("cap"), f"End goes to the last option, scrolled into view, the menu still no taller than its cap, got {le.get('at')} scroll {le.get('scroll')}")
check(facts("long-home").get("at") == 0 and facts("long-home").get("scroll") == 0, "Home goes back to the first")
lt = facts("long-typed")
check(lt.get("at") == 14 and row(lt).get("name") == "Item 15" and lt.get("atShows") is True and lt.get("typed") == "item 15", f"typing 'item 15' goes to the option of that name, got {row(lt).get('name')!r} (typed {lt.get('typed')!r})")
check(title("long-chosen", ) == "got:plain-input:Blue|plain-change:Blue|groups-input:Cherry|groups-change:Cherry|long-input:Item 15|long-change:Item 15", f"Enter chooses it and the page gets it, got {title('long-chosen')!r}")

# A box of rows and a page's own look-alike message.
check(facts("many-menu").get("open") is False, "a list of rows (multiple) opens no menu")
check("many-change:Three" in (title("many-title") or ""), f"and the press went to the browser's own list of rows, got {title('many-title')!r}")
check(facts("fake-menu").get("open") is False and (title("fake-title") or "").endswith("|fake-printed"), f"a page that prints a message like the panel's, with no token, opens nothing, got open {facts('fake-menu').get('open')}")

# A frame.
f = facts("frame-open")
check(f.get("open") is True and names(f) == ["Cat", "Dog", "Fox"], f"a list in a frame of the page's origin opens its menu, got {names(f)}")
check(near(f.get("asked", [0, 0]), under(f, 35, 405)), f"at the right place in the top page (the frame's place, border and padding, and the list's place in it: left 35, foot 405), got {f.get('asked')}")
check(f.get("width", 0) >= 200 and f.get("least") == 200, f"at least as wide as the list in the frame, got {f.get('width')}")
check((title("frame-chosen") or "").endswith("|frame-input:Dog|frame:Dog"), f"its choice lands in the frame (the frame's own input and change), got {title('frame-chosen')!r}")
check(title("other-title") == (title("frame-chosen") or "") + "|other-pressed", f"the press on a list in a frame from another origin reached it, got {title('other-title')!r}")
check(facts("other-menu").get("open") is False, "and it opens no menu (a list in a frame from another origin is left to the browser)")

# The view's zoom.
z = facts("zoom-open")
check(facts("zoom-page").get("zoom") == 1.5 and z.get("open") is True, "the page is at another zoom and its list opens the menu")
check(near(z.get("asked", [0, 0]), [(z.get("panelAt") or [0, 0])[0] + web[0] + 20 * 1.5, (z.get("panelAt") or [0, 0])[1] + web[1] + 52 * 1.5]), f"at that zoom the menu is under the list (the page's pixels times 1.5), got {z.get('asked')}")
check(z.get("width", 0) >= 360 and z.get("least") == 360, f"and as wide as the list is drawn (360), got {z.get('width')}")
check(facts("end-page").get("zoom") == 1, "the zoom is put back")

log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")
       # (The frame from another origin runs in a browser process of its own, which has no font settings in the
       # check's empty home folder.)
       and not x.startswith("Fontconfig error: Cannot load default config file")
       # (The frame from another origin is left to the browser, whose own pop-up needs a window that has been shown.)
       and not x.startswith("qt.qpa.wayland: Failed to create grabbing popup.")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a page's drop-down lists open the window's own menu under the list (also in a frame and at another zoom), a choice reaches the page as input and change, Escape changes nothing, the keys open it and move over a long list, and a box of rows, a frame from another origin and a look-alike console message open nothing")
PYEOF
