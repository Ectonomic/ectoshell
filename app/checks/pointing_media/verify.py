# Reads what the app and the stand-in wrote in the pointing check of the Media and Chart panels (pointing_media.sh)
# and fails on anything that is not right. Usage: verify.py <work folder> <yes|no: ffmpeg is installed>
import json, math, os, pathlib, re, struct, sys, zlib
work = pathlib.Path(sys.argv[1])
have_video = sys.argv[2] == "yes"
site = os.path.realpath(work / "site")
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text()) or {}
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
scenarios = json.loads((work / "scenarios.json").read_text())

def near(a, b, tolerance): return a is not None and b is not None and abs(a - b) <= tolerance
def clock(ms):
    s = int(ms // 1000); h, m, r = s // 3600, s % 3600 // 60, s % 60
    return (f"{h}:{m:02d}" if h else f"{m}") + f":{r:02d}"

def decode_png(path):
    """The window's picture as rows of (r, g, b), read with the standard library alone."""
    data = pathlib.Path(path).read_bytes()
    pos, idat, header = 8, b"", None
    while pos < len(data):
        size, kind = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + size]
        if kind == b"IHDR": header = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT": idat += body
        pos += 12 + size
    width, height, depth, color = header[:4]
    assert depth == 8 and color in (2, 6), header
    bpp = 3 if color == 2 else 4
    raw, stride, rows, prior = zlib.decompress(idat), width * bpp, [], bytearray(width * bpp)
    for y in range(height):
        kind, line = raw[y * (stride + 1)], bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        if kind == 1:
            for i in range(bpp, stride): line[i] = (line[i] + line[i - bpp]) & 255
        elif kind == 2:
            for i in range(stride): line[i] = (line[i] + prior[i]) & 255
        elif kind == 3:
            for i in range(stride): line[i] = (line[i] + ((line[i - bpp] if i >= bpp else 0) + prior[i]) // 2) & 255
        elif kind == 4:
            for i in range(stride):
                a, b, c = (line[i - bpp] if i >= bpp else 0), prior[i], (prior[i - bpp] if i >= bpp else 0)
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(line); prior = line
    return width, height, bpp, rows

# --- the Media panel -------------------------------------------------------------------------------------------
check(not facts("nobody-media").get("pointing") and facts("nobody-media").get("pointerEnabled") is False,
      "with a plain shell in the terminal pointing must not switch on or be offered in the Media panel")
check(facts("media-on").get("listener") is True and facts("media-on").get("pointing") is True and facts("media-on").get("pointerEnabled") is True,
      "with Claude Code in front, pointing switches on in the Media panel")
picture_path = os.path.join(site, "reel-6.png")
video_path = os.path.join(site, "cut.mp4")
W, H = 1000, 600
wanted = []   # the lines Claude Code must be given, in order
def on_picture(name, turns, zoom, drag, spot, note):
    p = facts(name)
    at = p.get("pointed") or {}
    u, v = spot
    check(near(at.get("u"), u, 0.002) and near(at.get("v"), v, 0.002),
          f"{name} (turned {turns} quarter(s), zoom {zoom}): a press where the picture's share {spot} is drawn must be told as that share, got {at}")
    check(p.get("turns") == turns, f"{name}: the picture must be turned {turns} quarter(s), it is {p.get('turns')}")
    check(p.get("pressed", {}).get("inStage") is True, f"{name}: the check's own press must land on the visible stage: {p.get('pressed')}")
    check(p.get("noteShown") is True and p.get("noteSent") is False, f"{name}: a note must open for the spot")
    check(p.get("foot", "").find("pointed at the picture") > 0, f"{name}: the foot must say what was pointed at, got {p.get('foot')!r}")
    # The mark sits on the spot: the picture's own corners as Qt drew them give where the share is.
    def where(f):
        c = f["corners"]; tl, tr, bl = c["topLeft"], c["topRight"], c["bottomLeft"]
        return [tl[i] + u * (tr[i] - tl[i]) + v * (bl[i] - tl[i]) for i in range(2)]
    here = where(p)
    stage = p["stage"]
    centre = [p["pinAt"][0] + p["pinAt"][2] / 2 + stage[0], p["pinAt"][1] + p["pinAt"][3] / 2 + stage[1]]
    check(near(centre[0], here[0], 1.5) and near(centre[1], here[1], 1.5), f"{name}: the mark must sit on the spot {here}, it is at {centre}")
    # The picture really is drawn that way: the window's own picture has, under the press, the colors the picture
    # has at that share (red grows to the right, green downward).
    try:
        width, height, bpp, rows = decode_png(work / f"media-{name}.png")
        ratio = width / p["windowWidth"]
        wx, wy = p["pressed"]["window"]
        px = rows[int(wy * ratio)][int(wx * ratio) * bpp:int(wx * ratio) * bpp + 3]
        check(abs(px[0] - 255 * u) <= 16 and abs(px[1] - 255 * v) <= 16,
              f"{name}: the window shows color {tuple(px)} under the press, a picture drawn the right way round has about {(round(255 * u), round(255 * v), 120)}")
    except Exception as e:
        check(False, f"{name}: the window's picture could not be read ({e!r})")
    s = facts(name + "-sent")
    check(s.get("noteSent") is True and s.get("noteText") == note, f"{name}: the note must show as sent, with its words")
    pc = lambda share: round(share * 100)
    wanted.append(f"I pointed at a spot in the picture {picture_path}, {pc(u)}% across and {pc(v)}% down "
                  f"(pixel {math.floor(u * W)}, {math.floor(v * H)} of {W} by {H})." + (f" {note}" if note else ""))
for scenario in scenarios["picture"]:
    on_picture(*scenario)
before, after = facts("quarter"), facts("quarter-dragged")
shift = [after["pinAt"][i] - before["pinAt"][i] for i in range(2)]
check(near(shift[0], -20, 1.5) and near(shift[1], -20, 1.5), f"dragging the picture 20 pixels must carry the mark with it, it moved {shift}")
b = facts("beside")
check(b.get("pointed") is None and b.get("noteShown") is False, "a press beside the picture must mark nothing and let go of the mark before it")
e1, e2 = facts("escape-1"), facts("escape-2")
check(e1.get("pointed") is None and e1.get("pointing") is True, "Escape must let go of the mark and keep pointing on")
check(e2.get("pointing") is False, "a second Escape must switch pointing off")
if have_video:
    o = facts("other")
    check(o.get("name") == "cut.mp4" and o.get("pointed") is None and o.get("pointing") is True, f"another picture or video must let go of the mark, got {o.get('name')} {o.get('pointed')}")
    v = facts("video")
    at = v.get("pointed") or {}
    u, vv = scenarios["video"][0]
    check(near(at.get("u"), u, 0.002) and near(at.get("v"), vv, 0.002), f"video: a press must be told as the share of the video's frame, got {at}")
    check(1400 <= v.get("positionMs", 0) <= 1600 and v.get("playing") is False, f"video: the check seeks to 1.5 seconds and never plays, got {v.get('positionMs')} {v.get('playing')}")
    check(near(at.get("ms"), v.get("positionMs"), 1), f"video: the moment must be the one the video is paused at, got {at.get('ms')} and {v.get('positionMs')}")
    check((v.get("sourceWidth"), v.get("sourceHeight")) == (320, 180), f"video: the frame must be 320 by 180, got {v.get('sourceWidth')} by {v.get('sourceHeight')}")
    c = v["corners"]
    here = [c["topLeft"][i] + u * (c["topRight"][i] - c["topLeft"][i]) + vv * (c["bottomLeft"][i] - c["topLeft"][i]) for i in range(2)]
    centre = [v["pinAt"][0] + 14 + v["stage"][0], v["pinAt"][1] + 14 + v["stage"][1]]
    check(near(centre[0], here[0], 1.5) and near(centre[1], here[1], 1.5), f"video: the mark must sit on the spot {here}, it is at {centre}")
    check(v.get("noteShown") is True and v.get("foot", "").find("pointed at the video") > 0, "video: a note must open and the foot must say what was pointed at")
    check(facts("video-sent").get("noteSent") is True, "video: the note must show as sent")
    wanted.append(f"I pointed at a spot in the video {video_path}, {round(u * 100)}% across and {round(vv * 100)}% down "
                  f"(pixel {math.floor(u * 320)}, {math.floor(vv * 180)} of 320 by 180), at {clock(v['positionMs'])} of {clock(v['videoMs'])}. {scenarios['video'][1]}")

# --- the Chart panel -------------------------------------------------------------------------------------------
weeks = [("Sep 28", 12), ("Oct 5", 31), ("Oct 12", 22), ("Oct 19", 44), ("Oct 26", 61), ("Nov 2", 38), ("Nov 9", 17)]
nc = facts("nobody-chart")
check(nc.get("panelPointing") is False and nc.get("pointerEnabled") is False, "with a plain shell in the terminal pointing must not switch on or be offered in the Chart panel")
on = facts("chart-on")
marks = on.get("marks") or []
check(len(marks) == len(weeks), f"the chart must draw one bar for each of its {len(weeks)} rows, the page has {len(marks)}")
if len(marks) == len(weeks):
    # The bars' own heights say which row each one is: the tallest is 61 commits, and the rest follow in proportion.
    tallest = max(m[3] for m in marks)
    check(all(near(marks[i][3] / tallest, weeks[i][1] / 61, 0.03) for i in range(len(weeks))), f"the bars' heights must follow the rows' values: {[round(m[3]) for m in marks]}")
    check(on.get("pointerEnabled") is True and on.get("panelPointing") is True, "with Claude Code in front, pointing switches on in the Chart panel")
    def mark_of(name, index, values):
        f = facts(name)
        p = f.get("pointed") or {}
        check(p.get("kind") == "bar" and p.get("values") == values, f"{name}: a press on bar {index} must name a bar with its values {values}, got {p.get('kind')} {p.get('values')}")
        m = marks[index]
        check(all(near(p.get(k), m[i], 1.5) for i, k in enumerate("xywh")), f"{name}: the mark must sit on the bar {m}, it is at {[p.get(k) for k in 'xywh']}")
        pin = f.get("pinAt") or [0, 0, 0, 0]
        check(near(pin[0], m[0] - 4, 1.5) and near(pin[2], m[2] + 8, 1.5), f"{name}: the lime line must stand 4 pixels outside the bar, got {pin}")
        check(f.get("noteShown") is True and f.get("noteSent") is False, f"{name}: a note must open above the bar")
        n = f.get("noteAt") or [0, 0, 0, 0]
        apart = n[0] + n[2] <= pin[0] or pin[0] + pin[2] <= n[0] or n[1] + n[3] <= pin[1] or pin[1] + pin[3] <= n[1]
        size = f.get("size") or [0, 0]
        check(apart, f"{name}: the note must not cover the mark, got {n} against {pin}")
        check(n[0] >= 0 and n[1] >= 0 and n[0] + n[2] <= size[0] and n[1] + n[3] <= size[1], f"{name}: the note must stay inside the page {size}, got {n}")
        return f
    mark_of("chart-bar", 4, [["Week of", "Oct 26"], ["Commits", "61"]])
    s = facts("chart-sent")
    check(s.get("noteSent") is True and s.get("noteText") == "What landed this week?", "the chart's note must show as sent, with its words")
    try:
        # The chart's bar is drawn under the lime line: the window's own picture has lime where the line is.
        width, height, bpp, rows = decode_png(work / "chart-pointed.png")
        lime = 0
        for row in rows:
            for x in range(0, width * bpp, bpp):
                r, g, b = row[x], row[x + 1], row[x + 2]
                if abs(r - 200) < 40 and g > 200 and b < 90: lime += 1
        check(lime > 100, f"the window must show the bar's lime line, it holds {lime} lime pixels")
    except Exception as e:
        check(False, f"the chart's window picture could not be read ({e!r})")
    mark_of("chart-second", 1, [["Week of", "Oct 5"], ["Commits", "31"]])
    check(facts("chart-second").get("noteSent") is False, "pointing at another bar must start a new note")
    c = facts("chart-empty")
    check(c.get("pointed") is None and c.get("noteShown") is False, "a press on the empty plot must mark nothing")
    c = facts("chart-axis")
    check(c.get("pointed") is None and c.get("noteShown") is False, "a press on an axis label must mark nothing")
    e1, e2 = facts("chart-escape-1"), facts("chart-escape-2")
    check(e1.get("pointed") is None and e1.get("pointing") is True and e1.get("panelPointing") is True, f"Escape on the chart must let go of the mark and keep pointing on: {e1.get('pointed')} {e1.get('pointing')}")
    check(e2.get("pointing") is False and e2.get("panelPointing") is False, "a second Escape must switch pointing off in the page and in the panel")
    a = facts("chart-another")
    check(a.get("pointed") is None and a.get("noteShown") is False, "another chart must let go of the mark")
    check(str(a.get("chartTitle", "")).endswith(" again"), f"the page must be told the new chart's title, it holds {a.get('chartTitle')!r}")
wanted.append('I pointed at a bar in the chart "Commits per week" in the Chart panel (Week of: Oct 26, Commits: 61). What landed this week?')
wanted.append('I pointed at a bar in the chart "Commits per week" in the Chart panel (Week of: Oct 5, Commits: 31).')

for name in ("gone-media", "gone-chart"):
    g = facts(name)
    check(g.get("pointing") is False and g.get("pointerEnabled") is False, f"{name}: with Claude Code gone from the terminal pointing must be off and not offered, got {g.get('pointing')} {g.get('pointerEnabled')}")

# --- what Claude Code was given -------------------------------------------------------------------------------
heard_file = work / "heard.txt"
heard = heard_file.read_text().splitlines() if heard_file.exists() else []
heard = [l.replace(str(work / "site"), site) for l in heard]
check(heard == wanted, "Claude Code must be given each pointing as one message:\n   got    " + "\n          ".join(heard) + "\n   wanted " + "\n          ".join(wanted))
log = [l for l in (work / "app.log").read_text().splitlines()
       if l.strip() and "DevTools listening" not in l and "GBM is not supported" not in l and "mime_util_xdg.cc" not in l]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: pointing in the Media panel (a picture zoomed, dragged and turned each way" + (", a video paused at a moment" if have_video else ", no ffmpeg so no video")
      + ") and in the Chart panel (a bar's own values, nothing marked on nothing) reaches Claude Code as one message each")
