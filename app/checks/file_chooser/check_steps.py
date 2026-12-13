"""What the mouse run of the file chooser must show (see ../file_chooser.sh)."""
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
    """What the page's four file inputs hold: {id: {changes, files}}."""
    try:
        return json.loads(facts(name).get("title", "|{}").split("|", 1)[1])
    except Exception:
        failures.append(f"{name}: the page's title is not what the check's page writes")
        return {}


DOCS = ["locked", "subdir", "alpha.txt", "Beta.png", "big.bin", "gamma.pdf", "notes.md", "scene.madeup"]

# The window it is: the app's own, modal to the app's window and centered on it, with the places of the home folder.
o = facts("opened")
check(o.get("open") is True and o.get("mode") == "open" and o.get("title") == "Choose a file", f"a press on a file input opens the chooser for one file, got {o.get('open')}, {o.get('mode')}, {o.get('title')!r}")
d = o.get("dress") or {}
check(d.get("frameless") is True and (d.get("bar") or {}).get("buttons") == ["close"] and (d.get("bar") or {}).get("title") == "Choose a file",
      f"it wears the app's own frame and title bar with a close button, got {d.get('frameless')}, {d.get('bar')}")
check(o.get("modal") is True and o.get("transient") is True, f"it is modal to the app's window (a window of its own with the app's as its transient parent), got modal {o.get('modal')}, transient {o.get('transient')}")
host = o.get("hostAt") or [0, 0, 0, 0]
size = o.get("size") or [0, 0]
check(o.get("at") == [round(host[0] + (host[2] - size[0]) / 2), round(host[1] + (host[3] - size[1]) / 2)], f"it is centered on the app's window, got {o.get('at')} for a window {host} and a chooser {size}")
check(o.get("places") == ["Home", "Desktop", "Documents", "Downloads"], f"the places are the home folder's own four, got {o.get('places')}")
check(short(o.get("folder")) == "~" and o.get("entries") == ["Desktop", "Documents", "Downloads"], f"it opens in the home folder, which holds its three folders, got {short(o.get('folder'))}, {o.get('entries')}")
check(o.get("filters") == ["All files"] and o.get("dropdown") is False, f"a page that names no types gets no drop-down, got {o.get('filters')}, {o.get('dropdown')}")
check(o.get("backOn") is False and o.get("upOn") is True, f"Back cannot be pressed before there is a folder to go back to, and Up can, got {o.get('backOn')}, {o.get('upOn')}")
check(facts("went-up").get("backOn") is True, "and Back can once a folder has been left")
check(o.get("canChoose") is False and o.get("listKeys") is True, f"nothing can be chosen yet and the keyboard is in the list, got {o.get('canChoose')}, {o.get('listKeys')}")

# One file: the place, the list as it should be sorted, a press on a file, and the name reaches the page.
c = facts("documents")
check(short(c.get("folder")) == "~/Documents" and c.get("entries") == DOCS, f"a place opens its folder, folders first and then files by name, got {short(c.get('folder'))}, {c.get('entries')}")
check(c.get("folders") == ["locked", "subdir"] and c.get("sizes") == ["", "", "5 B", "20 B", "2.0 kB", "300 B", "40 B", "7 B"], f"sizes are shown in words and folders have none, got {c.get('sizes')}")
check(c.get("pathText") == c.get("folder"), "the path bar shows the folder")
hs, sa, hd, da = (c.get("headings") or [[0]] * 3)[1], c.get("sizeAt") or [0, 0], (c.get("headings") or [[0]] * 3)[2], c.get("dateAt") or [0, 0]
check(abs(hs[0] - (sa[0] + sa[1]) / 2) <= 2 and abs(hd[0] - (da[0] + da[1]) / 2) <= 2, f"the headings Size and Modified stand over their columns, got {hs[0]} over {sa}, {hd[0]} over {da}")
check(facts("picked-one").get("picked") == ["alpha.txt"] and facts("picked-one").get("canChoose") is True, f"a press on a file chooses it and the button can be pressed, got {facts('picked-one').get('picked')}")
check(facts("closed-one").get("open") is False, "Choose closes the chooser")
one = (page("page-one").get("one") or {})
check(one.get("files") == ["alpha.txt:5"] and one.get("changes") == 1, f"the page got the file's name and size, once, got {one}")

# Several: Ctrl adds, Shift takes a range from the last press, Ctrl again lets one go.
mo = facts("many-opened")
check(mo.get("mode") == "multiple" and mo.get("title") == "Choose files", f"an input that takes several opens a chooser of several, got {mo.get('mode')}, {mo.get('title')!r}")
check(facts("many-ctrl").get("picked") == ["alpha.txt", "big.bin"] and facts("many-ctrl").get("note") == "2 files chosen", f"Ctrl adds a file to what is chosen, got {facts('many-ctrl').get('picked')}, {facts('many-ctrl').get('note')!r}")
check(facts("many-shift").get("picked") == ["big.bin", "gamma.pdf", "notes.md"], f"Shift takes the range from the last press, got {facts('many-shift').get('picked')}")
check(facts("many-toggled").get("picked") == ["big.bin", "gamma.pdf", "notes.md"], f"Ctrl on a file twice leaves what was chosen as it was, got {facts('many-toggled').get('picked')}")
many = (page("page-many").get("many") or {})
check(many.get("files") == ["big.bin:2000", "gamma.pdf:300", "notes.md:40"] and many.get("changes") == 1, f"the page got all three files, got {many}")

# A folder is never chosen as a file, and a plain press takes one file alone.
fp = facts("folder-pressed")
check(fp.get("picked") == [] and fp.get("currentName") == "subdir" and fp.get("canChoose") is False, f"a press on a folder in a chooser of files chooses nothing, got {fp.get('picked')}, {fp.get('canChoose')}")
check(facts("one-again").get("picked") == ["Beta.png"], f"a plain press chooses that file alone, got {facts('one-again').get('picked')}")
check(facts("cancelled").get("open") is False, "Cancel closes the chooser")

# The filter: what the page accepts (from the desktop's own list of names), and All files.
fo = facts("filter-opened")
check(fo.get("accept") == ["image/*", ".pdf"] and fo.get("filters") == ["Images, .pdf", "All files"] and fo.get("dropdown") is True, f"the drop-down offers what the page accepts and All files, got {fo.get('accept')}, {fo.get('filters')}")
check(fo.get("entries") == ["locked", "subdir", "Beta.png", "gamma.pdf", "scene.madeup"], f"only the folders and the accepted files are listed (and an ending only this desktop's list names), got {fo.get('entries')}")
check([r.get("name") for r in (facts("filter-menu").get("items") or [])] == ["Images, .pdf", "All files"] and facts("filter-menu").get("open") is True, f"the drop-down opens the window's own menu with both, got {facts('filter-menu')}")
check(facts("filter-all").get("filterAt") == 1 and facts("filter-all").get("entries") == DOCS, f"All files lists every file, got {facts('filter-all').get('entries')}")
check(facts("filter-back").get("filterAt") == 0 and facts("filter-back").get("entries") == fo.get("entries"), "the first choice filters again")
pf = (page("page-filter").get("pictures") or {})
check(pf.get("changes") == 0 and pf.get("files") == [], f"Cancel leaves the page's input as it was, got {pf}")

# Hidden names and the sort.
check(facts("hidden-on").get("entries") == ["locked", "subdir", ".hidden.txt"] + DOCS[2:] and facts("hidden-on").get("showHidden") is True, f"the toggle shows hidden names, got {facts('hidden-on').get('entries')}")
check(facts("hidden-off").get("entries") == DOCS and facts("hidden-off").get("showHidden") is False, "and hides them again")
s = facts("sort-size")
check(s.get("sortKey") == "size" and s.get("descending") is False and s.get("entries") == ["locked", "subdir", "alpha.txt", "scene.madeup", "Beta.png", "notes.md", "gamma.pdf", "big.bin"], f"a press on Size sorts by size, folders first, got {s.get('entries')}")
sd = facts("sort-size-down")
check(sd.get("descending") is True and sd.get("entries")[2:] == ["big.bin", "gamma.pdf", "notes.md", "Beta.png", "scene.madeup", "alpha.txt"] and sd.get("entries")[:2] == ["subdir", "locked"], f"a second press turns the order round, folders still first, got {sd.get('entries')}")
check(facts("sort-modified").get("entries") == ["locked", "subdir", "alpha.txt", "big.bin", "Beta.png", "notes.md", "gamma.pdf", "scene.madeup"], f"a press on Modified sorts by when they changed, got {facts('sort-modified').get('entries')}")
check(facts("sort-name").get("entries") == DOCS and facts("sort-name").get("descending") is False, "and Name sorts by name again")

# Up, back, and the path bar.
check(short(facts("went-up").get("folder")) == "~" and facts("went-up").get("currentName") == "Documents", f"Up goes to the folder above with the one it came from chosen, got {short(facts('went-up').get('folder'))}, {facts('went-up').get('currentName')}")
check(short(facts("went-back").get("folder")) == "~/Documents", "Back returns to the folder before")
pb = facts("path-bad")
check(pb.get("pathWrong") is True and pb.get("note") == "Nothing is at that path." and short(pb.get("folder")) == "~/Documents", f"a path that leads nowhere is marked and said so, and the folder stays, got {pb.get('pathWrong')}, {pb.get('note')!r}")
pfold = facts("path-folder")
check(short(pfold.get("folder")) == "~/Documents/subdir" and pfold.get("pathWrong") is False and pfold.get("entries") == ["deeper", "inner.txt"] and pfold.get("listKeys") is True, f"a typed path to a folder (with ~) goes there and gives the keyboard to the list, got {short(pfold.get('folder'))}, {pfold.get('entries')}")
check(facts("path-file").get("open") is False and (page("page-path").get("many") or {}).get("files") == ["inner.txt:11"], f"a typed path to a file chooses it, got {(page('page-path').get('many') or {})}")

# A double press opens a folder, or chooses a file.
check(short(facts("double-folder").get("folder")) == "~/Documents/subdir", "a double press on a folder opens it")
check(facts("double-file").get("open") is False and (page("page-double").get("one") or {}).get("files") == ["inner.txt:11"], f"a double press on a file chooses it, got {(page('page-double').get('one') or {})}")

# A chooser of folders.
dr = facts("dir-opened")
check(dr.get("mode") == "folder" and dr.get("title") == "Choose a folder" and dr.get("entries") == ["deeper"] and dr.get("canChoose") is True and dr.get("chooseWords") == "Choose", f"an input for a folder opens a chooser of folders, which lists only folders and can choose at once, got {dr.get('mode')}, {dr.get('entries')}")
fd = (page("page-dir").get("folder") or {})
names = sorted(f for f in fd.get("files", []) if not f.startswith(".:"))
check(names == ["inner.txt:11@subdir/inner.txt", "x.txt:2@subdir/deeper/x.txt"] and fd.get("changes") == 1, f"Choose with nothing chosen takes the folder it is in, and the page gets what is in it, got {fd}")

# A long list: the thumb, the wheel and the keys to its ends.
lg = facts("long")
check(lg.get("rows") == 80 and lg.get("thumb") is True and lg.get("scrolled") == 0 and lg.get("listFits") is False, f"a long list has a thumb and starts at its top, got rows {lg.get('rows')}, thumb {lg.get('thumb')}")
check((facts("long-wheel").get("scrolled") or 0) > 20, f"the wheel scrolls the list, got {facts('long-wheel').get('scrolled')}")
check((facts("long-thumb").get("scrolled") or 0) > (facts("long-wheel").get("scrolled") or 0) + 20, f"pulling the thumb scrolls it, got {facts('long-thumb').get('scrolled')} after {facts('long-wheel').get('scrolled')}")
le = facts("long-end")
check(le.get("current") == 79 and le.get("currentInView") is True and le.get("picked") == ["f80.txt"], f"End goes to the last row and shows it, got {le.get('current')}, in view {le.get('currentInView')}")
lh = facts("long-home")
check(lh.get("current") == 0 and lh.get("currentInView") is True and lh.get("scrolled") == 0, f"Home goes back to the first, got {lh.get('current')}, scrolled {lh.get('scrolled')}")

# A save, asked by the page's own picker (showSaveFilePicker): the engine's suggestion is a whole path, which becomes a folder and a name.
sv = facts("save-opened")
check(sv.get("mode") == "save" and sv.get("title") == "Save as" and sv.get("saveName") == "report.txt" and short(sv.get("folder")) == "~/Documents" and sv.get("chooseWords") == "Save" and sv.get("canChoose") is True,
      f"the page's own save opens the chooser as a save in the folder the browser suggests, with the name the page suggested, got {sv.get('mode')}, {sv.get('saveName')!r}, {short(sv.get('folder'))}")
saved_title = facts("page-save").get("title", "")
check(saved_title.startswith("saved:report.txt|") and (work / "home" / "Documents" / "report.txt").is_file(), f"Save gives the page the file it named, got {saved_title[:40]!r}")

# A folder that cannot be read says so where the list would be.
lk = facts("locked")
check(short(lk.get("folder")) == "~/Documents/locked" and lk.get("entries") == [] and lk.get("error") == "You do not have permission to open this folder." and lk.get("emptyWords") == lk.get("error"),
      f"a folder that cannot be read says why in plain words where its list would be, got {lk.get('error')!r}, {lk.get('emptyWords')!r}")
check(facts("locked-up").get("currentName") == "locked" and short(facts("locked-up").get("folder")) == "~/Documents", "Up from it returns with it chosen")

# The desktop closing it and Escape both tell the page no.
check(facts("desktop-closed").get("open") is False and facts("escaped").get("open") is False, f"the desktop closing the window, and Escape, close the chooser, got {facts('desktop-closed').get('open')}, {facts('escaped').get('open')}")
pe = (page("page-end").get("pictures") or {})
check(pe.get("changes") == 0 and pe.get("files") == [], f"and the page's input is left as it was, got {pe}")

# Once the chooser is closed, however it was, the page is not left waiting for an answer.
for name in ["chosen", "cancelled", "path", "double", "desktop", "escaped", "save"]:
    check(facts("pf-" + name).get("filing") is False, f"after the chooser closed ({name}) the page is not left waiting, got {facts('pf-' + name).get('filing')}")

log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures))
    sys.exit(1)
print("ok: the page's file inputs open the app's own chooser, which lists, sorts, filters and chooses files and folders, and the page gets what was chosen")
