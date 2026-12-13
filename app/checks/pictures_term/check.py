# The reading half of checks/pictures_term.sh: what the steps saved, checked against what must hold.
import json, os, re, subprocess, sys, pathlib

work = pathlib.Path(sys.argv[1])
failures = []


def check(ok, what):
    if not ok:
        failures.append(what)


def facts(name):
    path = work / f"{name}.json"
    if not path.exists():
        failures.append(f"{name}: the steps saved no facts")
        return None
    return json.loads(path.read_text())


def rows(name):
    path = work / f"{name}.txt"
    if not path.exists():
        failures.append(f"{name}: the steps saved no screen")
        return []
    return path.read_text().split("\n")[:-1]


def text(name):
    path = work / f"{name}.txt"
    return path.read_text() if path.exists() else None


def shown_gaps(f):
    return [g for g in f["layout"]["gaps"] if g["state"] == "shown"]


def rows_laid_out(f, label, painted=False):
    """Every row sits where the gaps put it: the rows under a gap have not moved and each gap lifts the rows at and
    above its own row by its lines. Checked as the pointer maps them, and, with `painted`, as the scene was drawn."""
    lay = f["layout"]
    lh, pad = lay["lineHeight"], lay["paddingY"]
    tops = lay["painted"] if painted else lay["rowTops"]
    check(len(tops) == lay["rows"], f"{label}: {len(tops)} row positions for {lay['rows']} rows")
    gaps = shown_gaps(f)
    for k, top in enumerate(tops):
        lifted = sum(g["lines"] for g in gaps if g["row"] >= k)
        want = pad + k * lh - lifted * lh
        check(abs(top - want) < 0.01, f"{label}: row {k} sits at {top}, it must be at {want} (lifted by {lifted} lines)")
        if not lifted:
            check(abs(top - (pad + k * lh)) < 0.01, f"{label}: row {k} is under every gap and must not have moved")


def under_its_line(f, dump, label, must_hold, alone=True):
    """The lowest gap is right under the line that holds `must_hold`, and its thumbnails stand in it, 100 pixels tall."""
    gaps = shown_gaps(f)
    check(len(gaps) == 1 or not alone, f"{label}: one gap must be showing, got {len(gaps)}")
    if not gaps or (alone and len(gaps) != 1):
        return None
    g = max(gaps, key=lambda gap: gap["row"])
    r = g["row"]
    # A result line the terminal wrapped is one line, and the gap goes under its last row.
    held = [dump[i] for i in range(max(0, r - 2), r + 1) if i < len(dump)]
    check(0 <= r < len(dump) and must_hold in "".join(held) and (must_hold in dump[r] or any(must_hold in h for h in held[:-1])), f"{label}: the gap must be under the line holding {must_hold!r}, rows {r - 2}..{r} read {held!r}")
    check(g["lines"] == 5 and abs(g["height"] - 110) < 0.01, f"{label}: the gap must be five lines (110 pixels), got {g['lines']} lines {g['height']} pixels")
    lay = f["layout"]
    check(abs(g["top"] - (lay["rowTops"][r] + lay["lineHeight"])) < 0.01, f"{label}: the gap must start right under its row")
    for t in f["thumbs"]:
        if not (g["top"] - 1 <= t["y"] <= g["top"] + g["height"]):
            continue
        check(abs(t["y"] - (g["top"] + 5)) < 1 and abs(t["height"] - 100) < 0.01, f"{label}: {t['name']} must be 100 pixels tall, centered in the gap (y {t['y']}, gap {g['top']})")
    return g


# 1. Three reads in a row: one row of three thumbnails under the last read's result line.
a = facts("a")
a_painted = facts("a-painted")
dump_a = rows("a")
if a and a_painted:
    check([t["name"] for t in a["thumbs"]] == ["reel-1.png", "reel-6.png", "reel-9.png"], f"three reads must give one row of three thumbnails in order, got {[t['name'] for t in a['thumbs']]}")
    g = under_its_line(a, dump_a, "after three reads", "Read image")
    if g:
        r = g["row"]
        check("reel-9.png" in dump_a[r - 1], f"the gap must be under the LAST read's result line; the line above it reads {dump_a[r - 1]!r}")
        check(dump_a[r + 2] == "tail 1", f"the text printed after the reads must be under the gap, row {r + 2} reads {dump_a[r + 2]!r}")
        check(g["row"] - 1 >= 0 and a["layout"]["first"] == 5, f"five lines of room push five rows out of view at the top, first row in view is {a['layout']['first']}")
    rows_laid_out(a, "rows as laid out")
    rows_laid_out(a_painted, "rows as painted", painted=True)
    check(a_painted["layout"]["painted"] == a["layout"]["rowTops"], "the painted rows must be the laid-out rows")
    widths = [round(t["width"]) for t in a["thumbs"]]
    check(widths == [160, 100, 178], f"thumbnails are as wide as their pictures at 100 tall (640x400, 480x480, 640x360), got {widths}")
    lay = a["layout"]
    start = lay["padding"] + 5 * lay["cellWidth"]
    xs = [t["x"] for t in a["thumbs"]]
    check(bool(xs) and abs(xs[0] - start) < 1.5, f"the row starts five characters in ({start}), got {xs[:1]}")
    check(all(abs(xs[i + 1] - (xs[i] + a["thumbs"][i]["width"] + 8)) < 1.5 for i in range(len(xs) - 1)), f"thumbnails are 8 pixels apart, got {xs}")
    check(all(t["kind"] == "picture" for t in a["thumbs"]), "reads are pictures")

# 2. The pointer: a press in the gap, a triple press above it and below it, and a drag across it.
gap_press = text("gap-press")
check(gap_press == "", f"a press in the gap belongs to no cell and selects nothing, got {gap_press!r}")
if a and dump_a and shown_gaps(a):
    r = shown_gaps(a)[0]["row"]
    above, below, across = text("above"), text("below"), text("across")
    check(above is not None and above.strip() == dump_a[r - 4].strip(), f"a press above the gap must select the row it is on ({dump_a[r - 4].strip()!r}), got {above!r}")
    check(below is not None and below.strip() == "tail 1", f"a press below the gap must select the row it is on ('tail 1'), got {below!r}")
    if across is not None:
        parts = across.split("\n")
        check(len(parts) == 4, f"a drag from the row above the gap to the row below it must select the four rows between, with nothing for the gap, got {parts!r}")
        if len(parts) == 4:
            check(parts[1] == dump_a[r].rstrip() and parts[2] == "", f"the rows in the middle must be whole, got {parts[1:3]!r}")
            first = dump_a[r - 1].rstrip()
            check(first.endswith(parts[0]) and 2 <= len(first) - len(parts[0]) <= 4, f"the drag starts in the row above the gap at the pointer's column, got {parts[0]!r}")
            check("tail 1".startswith(parts[3]) and parts[3] != "", f"the drag ends in the row below the gap, got {parts[3]!r}")
    else:
        check(False, "the drag across the gap saved nothing")

# 3. A press on the second thumbnail opens that file in the Media panel.
pressed = facts("pressed")
if pressed:
    m = pressed["media"]
    check(m["panel"] == "media" and m["name"] == "reel-6.png" and m["count"] == 3, f"a press on the second thumbnail must open reel-6.png in the Media panel, got {m}")
    check([t["on"] for t in pressed["thumbs"]] == [False, True, False], f"the picture showing in the panel must be ringed, got {[t['on'] for t in pressed['thumbs']]}")

# A window resize changes how many rows there are; the row of pictures stays under its line, and back again.
r, r2 = facts("r"), facts("r2")
if r:
    check(r["layout"]["rows"] < a["layout"]["rows"] if a else True, f"the smaller window must have fewer rows, got {r['layout']['rows']}")
    under_its_line(r, rows("r"), "after the window got smaller", "Read image")
    rows_laid_out(r, "after the window got smaller")
    check(len(r["thumbs"]) == 3, f"the three thumbnails must stay through a resize, got {len(r['thumbs'])}")
if r2:
    under_its_line(r2, rows("r2"), "after the window got its size back", "Read image")
    rows_laid_out(r2, "after the window got its size back")

# 4. Output that scrolls the lines up carries the row with them; it goes when they leave the view and comes back.
b, dump_b = facts("b"), rows("b")
# The rows moving does not make the thumbnails again (each made its picture or opened its video anew, at every line of
# output and every step of the wheel, which made the terminal slow to draw and to scroll with pictures in it).
check(a.get("built") == 3 and b.get("built") == 3, f"the three thumbnails are made once and kept while output moves their row, got {a.get('built')} made before the output and {b.get('built')} after")
if b and r2:
    gb = under_its_line(b, dump_b, "after output scrolled the lines up", "Read image")
    if gb and shown_gaps(r2):
        check(gb["row"] < shown_gaps(r2)[0]["row"], f"the lines scrolled up, so the gap's row must be higher: {shown_gaps(r2)[0]['row']} then {gb['row']}")
        check(len(b["thumbs"]) == 3 and "reel-9.png" in dump_b[gb["row"] - 1], "the three thumbnails must still be under the last read")
        moved = shown_gaps(r2)[0]["row"] - gb["row"]
        check(all(abs(tb["y"] - (ta["y"] - moved * 22)) < 1 for ta, tb in zip(r2["thumbs"], b["thumbs"])), f"the thumbnails must move up with their line, {moved} rows")
    rows_laid_out(b, "after output (laid out)")
c, c_top, c_back = facts("c"), facts("c-top"), facts("c-back")
if c:
    check(not shown_gaps(c) and not c["thumbs"], f"once the lines are out of view the row of pictures must be gone, got {len(c['thumbs'])} thumbnails")
    rows_laid_out(c, "with the pictures out of view")
    check(all(g["state"] == "out" for g in c["layout"]["gaps"]) and len(c["layout"]["gaps"]) == 1, f"the gap must wait out of view, not be dropped: {c['layout']['gaps']}")
if c_top:
    g = under_its_line(c_top, rows("c-top"), "scrolled back up to the lines", "Read image")
    check(len(c_top["thumbs"]) == 3, f"scrolled back up, the three thumbnails must be back, got {len(c_top['thumbs'])}")
    # (Made anew, each read its picture again and stood empty until it had.)
    check(c_top.get("built") == 3, f"the thumbnails that left the view and came back are the ones made before, not made anew: {c_top.get('built')} made for three")
    rows_laid_out(c_top, "scrolled back up")
if c_back:
    check(not c_back["thumbs"], "scrolled down again, the row of pictures must be gone")

# 5. A media_show call gets its row, under its result line (the call's own line wraps onto more rows).
d, dump_d = facts("d"), rows("d")
if d:
    check([t["name"] for t in d["thumbs"]] == ["shown 2.png"], f"a media_show call must get a row with its picture, got {[t['name'] for t in d['thumbs']]}")
    under_its_line(d, dump_d, "after media_show", "showing in the Media panel")
    rows_laid_out(d, "after media_show")
e, dump_e = facts("e"), rows("e")
if e:
    lines_e = "\n".join(dump_e)
    if "STAGE E made" in lines_e:
        check([t["name"] for t in e["thumbs"]][-1:] == ["cut.mp4"], f"a video opened with media_show must get a row, got {[t['name'] for t in e['thumbs']]}")
        if e["thumbs"]:
            t = e["thumbs"][-1]
            check(t["kind"] == "video" and 1500 <= t["length"] <= 2500, f"a video's thumbnail must carry its length (2 seconds), got {t['kind']} {t['length']}")
            check(abs(t["width"] - 178) < 2, f"a 16:9 video's thumbnail is 178 wide, got {t['width']}")
            # The still picture is a file in the app's cache (here the check's own), made in a window that is not shown,
            # and holds the video's first frame: ffmpeg's test pattern, bars of many colors, never one flat tile.
            still = t.get("still", "").removeprefix("file://")
            check(still.startswith(os.path.join(str(work), "cache") + "/") and os.path.isfile(still),
                  f"a video's thumbnail must draw a still picture kept in the app's cache, got {t.get('still')!r}")
            if os.path.isfile(still):
                gray = subprocess.run(["ffmpeg", "-v", "error", "-i", still, "-vf", "scale=8:8", "-f", "rawvideo", "-pix_fmt", "gray", "-"],
                                      capture_output=True).stdout
                check(len(gray) == 64 and max(gray) - min(gray) > 60, f"the still picture must hold the video's frame, not a flat tile (gray {min(gray or b'0')} to {max(gray or b'0')})")
        under_its_line(e, dump_e, "after a video", "showing in the Media panel", alone=False)
    else:
        print("note: ffmpeg is not installed, so no video was made")

# 6. A program that asked for the mouse is told the right rows, and nothing for the gap.
f = facts("f")
mouse = text("mouse")
if f and mouse is not None and shown_gaps(f):
    r = shown_gaps(f)[-1]["row"]
    events = [(int(b_), int(col), int(row), kind) for b_, col, row, kind in re.findall(r"\\x1b\[<(\d+);(\d+);(\d+)([Mm])", mouse)]
    want_rows = [r - 2 + 1, r - 2 + 1, r + 2 + 1, r + 2 + 1]
    check([(e_[0], e_[3]) for e_ in events] == [(0, "M"), (0, "m"), (0, "M"), (0, "m")], f"the program must get two presses and two releases (none for the press in the gap), got {events}")
    check([e_[2] for e_ in events] == want_rows, f"the reported rows must be the rows pressed (above and below the gap), want {want_rows}, got {[e_[2] for e_ in events]}")
elif f is not None:
    check(False, "the mouse run saved nothing")

# 7. Reads folded into one line with no names: the pictures still get their row, under that line.
g, dump_g = facts("g"), rows("g")
if g:
    check([t_["name"] for t_ in g["thumbs"]][-2:] == ["fold-1.png", "fold-2.png"], f"reads Claude Code folds into one line must still get a row, got {[t_['name'] for t_ in g['thumbs']]}")
    under_its_line(g, dump_g, "after folded reads", "Read 2 files", alone=False)

log = [l for l in (work / "app.log").read_text().splitlines() if l.strip()] if (work / "app.log").exists() else ["no log"]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
# A row stays under its line when the program draws its last lines anew lower down.
hp, h, dump_hp, dump_h = facts("h-placed"), facts("h"), rows("h-placed"), rows("h")
if hp and h:
    under_its_line(hp, dump_hp, "after a folded call", "Called ectoshell", alone=False)
    was = [i for i, line in enumerate(dump_hp) if "Called ectoshell" in line]
    now = [i for i, line in enumerate(dump_h) if "Called ectoshell" in line]
    check(was and now and "recap three" in "\n".join(dump_h), f"the stand-in drew its last lines anew lower down, got the call on rows {was} then {now}")
    check([t_["name"] for t_ in h["thumbs"]][-1:] == ["shown 3.png"], f"the picture is still shown after the redraw, got {[t_['name'] for t_ in h['thumbs']]}")
    under_its_line(h, dump_h, "after the program drew its lines anew", "Called ectoshell", alone=False)
# A press on a thumbnail opens the Media panel again after the person closed it.
closed, again = facts("closed"), facts("reopened")
if closed and again:
    check(closed["media"]["count"] == 0 and closed["media"]["panel"] != "media", f"the Media panel is closed and empty, got {closed['media']}")
    check(again["media"]["panel"] == "media" and again["media"]["name"] == "shown 3.png", f"a press on a thumbnail opens the Media panel again with that picture, got {again['media']}")
if failures:
    print("FAILED\n - " + "\n - ".join(failures))
    sys.exit(1)
print("ok: reads and media_show calls get a row of thumbnails under their line; the rows above move up five lines and the rows below stay; presses, selections and mouse reports map through the gap; the row follows its line out of view and back")
