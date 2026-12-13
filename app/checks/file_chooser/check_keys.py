"""What the keyboard run of the file chooser must show (see ../file_chooser_keys.sh): no pointer is used inside the chooser."""
import json, sys, pathlib

work = pathlib.Path(sys.argv[1])
home = str(work / "home")
failures = []


def check(ok, what):
    if not ok:
        failures.append(what)


def facts(name):
    try:
        return json.loads((work / f"{name}.json").read_text())
    except Exception as e:
        failures.append(f"{name}: nothing was written ({e})")
        return {}


def short(value):
    return value.replace(home, "~") if isinstance(value, str) else value


def page(name):
    try:
        return json.loads(facts(name).get("title", "|{}").split("|", 1)[1])
    except Exception:
        failures.append(f"{name}: the page's title is not what the check's page writes")
        return {}


# Down, and Enter on a folder opens it; Alt+Left goes back.
d = facts("k-down")
check(d.get("currentName") == "Documents" and d.get("picked") == [] and d.get("listKeys") is True, f"Down moves over the folders, which are not chosen, got {d.get('currentName')}, {d.get('picked')}")
check(short(facts("k-in-docs").get("folder")) == "~/Documents" and facts("k-in-docs").get("current") == -1, "Enter on a folder opens it")
check(short(facts("k-alt-left").get("folder")) == "~", "Alt+Left goes back")
# Typing the first letters of a name goes to it.
t = facts("k-typed")
check(t.get("currentName") == "Downloads" and t.get("typed") == "dow", f"typing the first letters of a name goes to it, got {t.get('currentName')}, {t.get('typed')!r}")
# The keys to the ends of a long list keep the row in view.
pd = facts("k-pgdn")
check(short(pd.get("folder")) == "~/Downloads" and pd.get("rows") == 80 and 3 <= pd.get("current") <= 20 and pd.get("currentInView") is True, f"Page Down goes a page on and shows the row, got {pd.get('current')}, in view {pd.get('currentInView')}")
pu = facts("k-pgup")
check(pu.get("current") < pd.get("current") and pu.get("currentInView") is True, f"Page Up goes a page back, got {pu.get('current')} after {pd.get('current')}")
e = facts("k-end")
check(e.get("current") == 79 and e.get("currentInView") is True and e.get("picked") == ["f80.txt"], f"End goes to the last row and chooses the file, got {e.get('current')}, {e.get('picked')}")
h = facts("k-home")
check(h.get("current") == 0 and h.get("currentInView") is True and h.get("picked") == ["f01.txt"] and h.get("scrolled") == 0, f"Home goes to the first, got {h.get('current')}, scrolled {h.get('scrolled')}")
# The folder above, by Backspace and by Alt+Up, with the folder just left chosen.
b = facts("k-backspace")
check(short(b.get("folder")) == "~" and b.get("currentName") == "Downloads", f"Backspace goes to the folder above with the one it came from chosen, got {short(b.get('folder'))}, {b.get('currentName')}")
au = facts("k-alt-up")
check(short(au.get("folder")) == "~" and au.get("currentName") == "Documents", f"Alt+Up does the same, got {short(au.get('folder'))}, {au.get('currentName')}")
# A file found by its first letters, hidden names by the keyboard, and Enter chooses it.
ty = facts("k-typeahead")
check(ty.get("currentName") == "gamma.pdf" and ty.get("picked") == ["gamma.pdf"], f"typing finds a file and chooses it, got {ty.get('currentName')}, {ty.get('picked')}")
hid = facts("k-hidden")
check(hid.get("showHidden") is True and ".hidden.txt" in hid.get("entries", []) and hid.get("currentName") == "gamma.pdf", f"Ctrl+H shows hidden names and keeps the row, got {hid.get('showHidden')}, {hid.get('currentName')}")
check(facts("k-chosen").get("open") is False and (page("k-page-one").get("one") or {}).get("files") == ["gamma.pdf:300"], f"Enter on the row chooses the file, and the page gets it, got {(page('k-page-one').get('one') or {})}")
# Several, from the keyboard.
sr = facts("k-shift-range")
check(sr.get("picked") == ["alpha.txt", "Beta.png", "big.bin"] and sr.get("mode") == "multiple", f"Shift with the arrows chooses a range (a folder in it is left out), got {sr.get('picked')}")
check(facts("k-all").get("picked") == ["alpha.txt", "Beta.png", "big.bin", "gamma.pdf", "notes.md", "scene.madeup"], f"Ctrl+A chooses every file, got {facts('k-all').get('picked')}")
many = (page("k-page-many").get("many") or {})
check(facts("k-chosen-many").get("open") is False and many.get("files") == ["Beta.png:20", "alpha.txt:5", "big.bin:2000", "gamma.pdf:300", "notes.md:40", "scene.madeup:7"], f"Ctrl+Enter chooses them all, and the page gets them, got {many}")
# The path bar and the drop-down.
pf = facts("k-path-focused")
check(pf.get("pathEditing") is True and pf.get("listKeys") is False, f"Ctrl+L puts the keyboard in the path bar, got {pf.get('pathEditing')}, {pf.get('listKeys')}")
check(facts("k-escaped").get("open") is False, "Escape in the path bar closes the chooser")
check(facts("k-menu").get("open") is True, f"Alt+Down opens the drop-down's menu, got {facts('k-menu')}")
kf = facts("k-filter")
check(kf.get("filterAt") == 1 and kf.get("entries")[-1] == "scene.madeup" and "alpha.txt" in kf.get("entries", []) and kf.get("open") is True, f"Down and Enter in the menu choose All files, got {kf.get('filterAt')}, {kf.get('entries')}")
pe = (page("k-page-end").get("pictures") or {})
check(pe.get("changes") == 0 and pe.get("files") == [], f"Escape tells the page no, and its input stays as it was, got {pe}")
# A save: a name that is there asks twice, a new name goes at once, and a folder's name is not taken.
so = facts("k-save-open")
check(so.get("mode") == "save" and so.get("title") == "Save as" and so.get("saveName") == "alpha.txt" and so.get("chooseWords") == "Save" and so.get("canChoose") is True and so.get("nameEditing") is True,
      f"a save opens with its name in a field that has the keyboard and a Save button, got {so.get('mode')}, {so.get('saveName')!r}, {so.get('chooseWords')}, {so.get('nameEditing')}")
sw = facts("k-save-warn")
check(sw.get("open") is True and sw.get("note") == "alpha.txt is already in this folder. Press Save again to replace the file." and sw.get("answered") == [], f"a name that is there asks before it goes on, got {sw.get('note')!r}, {sw.get('answered')}")
check(facts("k-save-typed").get("saveName") == "fresh.txt" and facts("k-save-typed").get("note") == "", "typing another name takes the warning away")
sd = facts("k-save-done")
docs = str(work / "home" / "Documents")
check(sd.get("open") is False and sd.get("answered") == [["%s/fresh.txt" % docs]], f"a new name is handed on whole, got {sd.get('answered')}")
sfo = facts("k-save-folder")
check(sfo.get("open") is True and sfo.get("note") == "subdir is a folder.", f"the name of a folder is not taken, got {sfo.get('note')!r}")
ans = facts("k-save-end").get("answered")
check(ans == [["%s/fresh.txt" % docs], ["%s/alpha.txt" % docs], "turned down"], f"Save pressed twice replaces, and Escape hands on nothing, got {ans}")

for name in ["k-escaped", "k-many"]:
    check(facts("pf-" + name).get("filing") is False, f"after the chooser closed ({name}) the page is not left waiting, got {facts('pf-' + name).get('filing')}")

log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures))
    sys.exit(1)
print("ok: the app's own file chooser is worked with the keyboard alone: the list, the path bar, the drop-down, several files and a save")
