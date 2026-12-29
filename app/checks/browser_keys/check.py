#!/usr/bin/python3 -I
# What browser_keys.sh holds, read from the facts the app wrote after each key (TestDriver.qml's keyFacts) and from what
# the program in the shell's terminal was sent. Argument: the check's folder.
import json, pathlib, re, sys

work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)

def load(kind):
    folder = work / kind
    try: plan = json.loads((folder / "plan.json").read_text())
    except Exception as e: failures.append(f"{kind}: no plan ({e})"); return {}
    facts = {}
    for n, action in enumerate(plan):
        try: facts[action["name"]] = json.loads((folder / f"facts-{n}.json").read_text())
        except Exception: pass
    if len(facts) < len(plan):
        missing = [a["name"] for a in plan if a["name"] not in facts]
        failures.append(f"{kind}: the run stopped before {missing[0]} ({len(missing)} of {len(plan)} actions have no facts; see driver.log)")
    return facts

B = load("browser")
def f(name): return B.get(name) or {}
def page(name): return f(name).get("page") or {}
def title(name): return str(page(name).get("title", ""))
def top(name):
    found = re.search(r"top:(\d+)", title(name)); return int(found.group(1)) if found else -1
def seen(name):
    found = re.search(r"seen:(.*)$", title(name)); return found.group(1).split() if found else None
def tabs(name): return [t["key"] for t in (f(name).get("tabs") or {}).get("tabs", []) if t["key"] == "browser" or t["key"].startswith("browser:")]
def keys_in(name): return f(name).get("keysIn")
def address(name): return str(page(name).get("address", ""))
def field(name): return f(name).get("address") or {}

if B:
    check(keys_in("start") == "browser", f"a press on the page gives it the keyboard, got {keys_in('start')!r}")
    # Scrolling is the page's own.
    check(top("space") > 0, f"Space scrolls the page down, got {top('space')}")
    check(top("end") > top("space"), f"End goes to the bottom, got {top('end')}")
    check(top("home") == 0, f"Home goes to the top, got {top('home')}")
    check(top("pagedown") > 0, f"PgDown scrolls down, got {top('pagedown')}")
    check(top("shift-space") == 0, f"Shift+Space scrolls up, got {top('shift-space')}")
    # Page tools.
    find = lambda name: page(name).get("find") or {}
    check(find("find").get("open") is True and find("find").get("editing") is True, f"Ctrl+F opens the find bar with the keyboard in it, got {find('find')}")
    check(find("find-esc").get("open") is False and keys_in("find-esc") == "browser", f"Escape closes it, got {find('find-esc')}")
    zooms = [round(page(n).get("zoom", 0), 2) for n in ("zoom-in", "zoom-out", "zoom-plus", "zoom-0")]
    check(zooms == [1.1, 1.0, 1.1, 1.0], f"Ctrl+=, Ctrl+minus, Ctrl+plus and Ctrl+0 zoom 110, 100, 110, 100 percent, got {zooms}")
    check(str(page("save").get("said", "")).endswith(".mhtml to Downloads"), f"Ctrl+S saves the page into Downloads, got {page('save').get('said')!r}")
    check(str(page("print").get("said", "")).endswith(".pdf to Downloads"), f"Ctrl+P prints (here, with no print service, to a PDF), got {page('print').get('said')!r}")
    check(len(tabs("source")) == 2 and address("source").startswith("view-source:") and keys_in("source") == tabs("source")[1],
          f"Ctrl+U opens the page's source in a tab of its own, got {tabs('source')} {address('source')!r} keys in {keys_in('source')!r}")
    check(tabs("source-close") == ["browser"] and keys_in("source-close") == "browser", f"Ctrl+W closes that tab and the keyboard is back in the page, got {tabs('source-close')} {keys_in('source-close')!r}")
    for key, name in (("F5", "f5"), ("Ctrl+R", "ctrl-r"), ("Ctrl+Shift+R", "ctrl-shift-r"), ("Shift+F5", "shift-f5")):
        before = "a" + str(["f5", "ctrl-r", "ctrl-shift-r", "shift-f5"].index(name) + 1)
        check("a" in (seen(before) or []) and seen(name) == [], f"{key} reloads the page (it forgets the key it was given), got {seen(before)} then {seen(name)}")
    check(address("link").endswith("/other.html"), f"a press on the link goes to the other page, got {address('link')!r}")
    check(address("back").endswith("/keys.html") and address("forward").endswith("/other.html") and address("back2").endswith("/keys.html"),
          f"Alt+Left and Alt+Right go back and forward, got {address('back')!r} {address('forward')!r}")
    # The link rules.
    check(len(tabs("ctrl-click")) == 2 and f("ctrl-click")["tabs"]["panel"] == "browser" and keys_in("ctrl-click") == "browser",
          f"Ctrl and a press open the link in a tab behind, and the keyboard stays in the page, got {tabs('ctrl-click')} showing {f('ctrl-click').get('tabs', {}).get('panel')!r} keys in {keys_in('ctrl-click')!r}")
    check(len(tabs("middle-click")) == 3 and f("middle-click")["tabs"]["panel"] == "browser" and keys_in("middle-click") == "browser",
          f"a middle press opens the link in a tab behind, got {tabs('middle-click')} keys in {keys_in('middle-click')!r}")
    T = tabs("ctrl-shift-click")
    check(len(T) == 4 and keys_in("ctrl-shift-click") == T[-1] and f("ctrl-shift-click")["tabs"]["panel"] == T[-1],
          f"Ctrl+Shift and a press open the link in a tab that comes forward with the keyboard, got {T} keys in {keys_in('ctrl-shift-click')!r}")
    # Going between tabs: only the Browser's tabs, round from the last to the first.
    if len(T) == 4:
        want = {"ctrl-tab": T[0], "ctrl-shift-tab": T[3], "ctrl-pagedown": T[0], "ctrl-pageup": T[3], "ctrl-2": T[1], "ctrl-9": T[3], "ctrl-1": T[0], "ctrl-8": T[0], "alt-2": T[1], "alt-9": T[3], "alt-1": T[0]}
        names = {"ctrl-tab": "Ctrl+Tab", "ctrl-shift-tab": "Ctrl+Shift+Tab", "ctrl-pagedown": "Ctrl+PgDown", "ctrl-pageup": "Ctrl+PgUp", "ctrl-2": "Ctrl+2",
                 "ctrl-9": "Ctrl+9", "ctrl-1": "Ctrl+1", "ctrl-8": "Ctrl+8 (there are four tabs)", "alt-2": "Alt+2", "alt-9": "Alt+9", "alt-1": "Alt+1"}
        for name, tab in want.items():
            got = (f(name).get("tabs") or {}).get("panel")
            check(got == tab and keys_in(name) == tab, f"{names[name]} shows {tab} with the keyboard in it, got {got!r} keys in {keys_in(name)!r}")
        check(tabs("move-right")[:2] == [T[1], T[0]], f"Ctrl+Shift+PgDown moves the tab a place right, got {tabs('move-right')}")
        check(tabs("move-left") == T, f"Ctrl+Shift+PgUp moves it back, got {tabs('move-left')}")
    # Closing the first tab, and having it back, within the run.
    check("browser" not in tabs("close-first") and len(tabs("close-first")) == 3 and keys_in("close-first") in tabs("close-first"),
          f"Ctrl+W closes the first tab, as its close button does, and the keyboard goes to the tab beside it, got {tabs('close-first')} keys in {keys_in('close-first')!r}")
    check("browser" in tabs("reopen-first") and keys_in("reopen-first") in ("browser", "") and address("reopen-first").endswith("/keys.html"),
          f"Ctrl+Shift+T opens it again on its page, got {tabs('reopen-first')} {address('reopen-first')!r}")
    check("browser" not in tabs("close-f4") and "browser" in tabs("reopen-f4"), f"Ctrl+F4 closes it too, got {tabs('close-f4')} then {tabs('reopen-f4')}")
    # A new tab, with the keyboard in its address field.
    new = [t for t in tabs("new") if t not in tabs("reopen-f4")]
    check(len(new) == 1 and keys_in("new") == (new or [""])[0] and field("new").get("keys") is True,
          f"Ctrl+T opens a new tab with the keyboard in its address field, got {tabs('new')} keys in {keys_in('new')!r} field {field('new')}")
    # A page that keeps keys of its own keeps those Chrome lets it keep, and never sees the tab keys.
    check("take=" in address("take-go") and keys_in("take-go") == (new or [""])[0], f"Enter in the address field goes to the page, got {address('take-go')!r}")
    check((page("take-find").get("find") or {}).get("open") is False and "ctrl-f" in (seen("take-find") or []),
          f"a page that takes Ctrl+F itself keeps it (no find bar), got {page('take-find').get('find')} {seen('take-find')}")
    check(field("take-l").get("keys") is False, f"a page that takes Ctrl+L keeps it, got {field('take-l')}")
    check("ctrl-l" in (seen("take-f5") or []), f"a page that takes F5 keeps it (no reload), got {seen('take-f5')}")
    check(keys_in("take-1") == (new or [""])[0], f"a page that takes Ctrl+1 keeps it, got keys in {keys_in('take-1')!r}")
    check(not str(page("take-s").get("said", "")).startswith("Saved"), f"a page that takes Ctrl+S keeps it, got {page('take-s').get('said')!r}")
    check(keys_in("take-tab") != (new or [""])[0], f"Ctrl+Tab still goes to the next tab from a page that would take it, got {keys_in('take-tab')!r}")
    check(keys_in("take-back") == (new or [""])[0], f"and Ctrl+Shift+Tab comes back, got {keys_in('take-back')!r}")
    check(len(tabs("take-new")) == len(tabs("take-back")) + 1, f"Ctrl+T still opens a tab from that page, got {tabs('take-new')}")
    check(tabs("take-new-close") == tabs("take-back"), f"and Ctrl+W closes it, got {tabs('take-new-close')}")
    check((new or [""])[0] not in tabs("take-close"), f"Ctrl+W closes the page that would take it, got {tabs('take-close')}")
    took = [p for p in (f("take-new-close").get("tabs") or {}).get("pages", []) if p.get("key") == (new or [""])[0]]
    page_seen = (re.search(r"seen:(.*)$", str(took[0].get("title", ""))).group(1).split() if took and "seen:" in str(took[0].get("title", "")) else None)
    check(page_seen is not None and not any(k in page_seen for k in ("ctrl-w", "ctrl-t", "ctrl-tab", "ctrl-shift-tab")),
          f"that page never sees the keys the browser keeps (Ctrl+W, Ctrl+T, Ctrl+Tab), got {page_seen}")
    # The address field.
    check(field("ctrl-l").get("keys") is True and field("ctrl-l").get("chosen", "") != "" and field("ctrl-l").get("chosen") == field("ctrl-l").get("text"),
          f"Ctrl+L puts the keyboard in the address field with the whole address chosen, got {field('ctrl-l')}")
    check(page("slow-go").get("loading") is True, f"a slow page loads, got {page('slow-go').get('loading')}")
    check(page("stop").get("loading") is False, f"Escape stops it, got {page('stop').get('loading')}")
    check(field("alt-d").get("keys") is True, f"Alt+D puts the keyboard in the address field, got {field('alt-d')}")
    check(address("ctrl-enter") == "https://www.example.com/", f"Ctrl+Enter makes a bare name a .com address, got {address('ctrl-enter')!r}")
    before, after = tabs("alt-d2"), tabs("alt-enter")
    check(len(after) == len(before) + 1 and address("alt-enter").endswith("/other.html") and keys_in("alt-enter") == after[-1] if after else False,
          f"Alt+Enter opens the address in a new tab that comes forward, got {after} {address('alt-enter')!r} keys in {keys_in('alt-enter')!r}")
    check(field("address-esc").get("keys") is False and keys_in("address-esc") == keys_in("alt-d3"), f"Escape gives the keyboard back to the page, got {field('address-esc')}")
    check(field("f6").get("keys") is True, f"F6 in the page goes to the address field, got {field('f6')}")
    check(keys_in("f6-again") == "" and not f("f6-again").get("termKeys") is None, f"F6 in the address field goes on to the window's next region, got keys in {keys_in('f6-again')!r}")
    check(keys_in("first") == "browser", f"Ctrl+1 goes to the first tab, got {keys_in('first')!r}")
    check(page("f11").get("full") is True and page("f11-again").get("full") is False, f"F11 puts the first tab full screen and takes it back, got {page('f11').get('full')} {page('f11-again').get('full')}")
    check(f("search").get("search") is True and f("search-esc").get("search") is False, f"Ctrl+Shift+P still opens the window's search from the Browser, got {f('search').get('search')}")
    check(len(f("inspect").get("devtools") or {}) == 1, f"F12 opens the web inspector, got {f('inspect').get('devtools')}")
    check(len(tabs("page-third")) > 1 and keys_in("second") == tabs("page-third")[1], f"Ctrl+2 goes to the second tab with the inspector open, got {keys_in('second')!r}")
    check(len(f("inspect-second").get("devtools") or {}) == 2, f"Ctrl+Shift+I opens the second tab's web inspector, got {f('inspect-second').get('devtools')}")

# (Argument 2, "browser", leaves the shell run out: the Browser part alone.)
S = load("shell") if sys.argv[2:] != ["browser"] else {}
def s(name): return S.get(name) or {}
if S:
    # The writing box, as it was before the Browser had keys of its own: the keys do nothing to the words there, but
    # Alt+D, Alt+1 and Alt+9 type the d, 1 or 9, Space a space, Ctrl+Enter and Alt+Enter send the words, and F6 goes to the next region.
    plan = json.loads((work / "shell" / "plan.json").read_text())
    keys = [a["press"] for a in plan if a["name"].startswith("box-")]
    changed = {"alt+d": "one two threed", "alt+1": "one two three1", "alt+9": "one two three9", "space": "one two three ", "ctrl+enter": "", "alt+enter": ""}
    for n, key in enumerate(keys):
        got = s(f"box-{n}")
        box = (got.get("box") or {}).get("text")
        check(box == changed.get(key, "one two three"), f"in the writing box {key} leaves {changed.get(key, 'one two three')!r}, got {box!r}")
        check(got.get("keysIn") == "" and len(got.get("tabs", {}).get("tabs", [])) == len(s("box-0").get("tabs", {}).get("tabs", [])),
              f"and {key} in the writing box does nothing to the Browser, got keys in {got.get('keysIn')!r}")
        moved = not str(got.get("focus", "")).startswith("QQuickTextEdit")
        check(moved == (key == "f6"), f"and {key} {'moves' if key == 'f6' else 'leaves'} the keyboard {'on' if key == 'f6' else 'in the box'}, got {got.get('focus')!r}")
    # The program in the terminal is sent the same bytes as before.
    want = {"ctrl+w": b"\x17", "ctrl+f4": b"\x1b[1;5S", "ctrl+t": b"\x14", "ctrl+tab": b"\x1b[27;5;9~", "ctrl+shift+tab": b"\x1b[27;6;9~", "ctrl+1": b"1",
            "ctrl+2": b"\x00", "ctrl+8": b"\x7f", "ctrl+9": b"9", "alt+1": b"\x1b1", "alt+9": b"\x1b9", "ctrl+shift+pageup": b"\x1b[5;6~", "ctrl+shift+pagedown": b"\x1b[6;6~", "ctrl+l": b"\x0c",
            "alt+d": b"\x1bd", "f6": b"\x1b[17~", "ctrl+r": b"\x12", "f5": b"\x1b[15~", "ctrl+shift+r": b"\x1b[114;6u", "shift+f5": b"\x1b[15;2~",
            "alt+left": b"\x1b[1;3D", "alt+right": b"\x1b[1;3C", "esc": b"\x1b", "ctrl+f": b"\x06", "ctrl+equal": b"\x1b[61;5u", "ctrl+minus": b"\x1b[45;5u",
            "ctrl+shift+equal": b"\x1b[43;5u", "ctrl+0": b"0", "ctrl+p": b"\x10", "ctrl+s": b"\x13", "ctrl+u": b"\x15", "f12": b"\x1b[24~",
            "ctrl+shift+i": b"\x1b[105;6u", "f11": b"\x1b[23~", "ctrl+enter": b"\x1b[27;5;13~", "alt+enter": b"\x1b\r", "space": b" ", "home": b"\x1b[H",
            "end": b"\x1b[F", "pagedown": b"\x1b[6~", "ctrl+g": b"\x07", "f3": b"\x1bOR"}
    try: sent = (work / "shell" / "shell.bin").read_bytes().split(b"x")
    except Exception as e: sent = []; failures.append(f"the program in the terminal wrote nothing ({e})")
    for n, key in enumerate(keys):
        got = sent[n] if n < len(sent) else None
        check(got == want.get(key), f"with a program in the terminal, {key} sends it {want.get(key)!r}, got {got!r}")
    check((s("new-shell").get("shells"), s("shell-back").get("shellAt"), s("shell-on").get("shellAt")) == (2, 0, 1),
          f"Ctrl+Shift+T opens a shell and Ctrl+PgUp and Ctrl+PgDown go between shells, got {s('new-shell').get('shells')} {s('shell-back').get('shellAt')} {s('shell-on').get('shellAt')}")

for kind in (["browser"] if sys.argv[2:] == ["browser"] else ["browser", "shell"]):
    try:
        # (Qt's browser's own words, which other checks allow too: the desktop's file types, and the web inspector's
        # fonts.)
        log = [x for x in (work / kind / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")
               and "mime.cache" not in x and "Fontconfig error: Cannot load default config file" not in x]
    except Exception: log = []
    check(not log, f"the app printed messages in the {kind} run: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: in the Browser panel the usual browser keys work (tabs, the address field, reloads, back and forward, the page's tools, scrolling, the link rules) and a page keeps the keys Chrome lets it keep"
      + ("" if sys.argv[2:] == ["browser"] else "; in a shell every one of the keys still reaches the shell as before"))
