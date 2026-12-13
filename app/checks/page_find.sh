#!/usr/bin/env bash
# Check: find in the Browser page. Ctrl+F opens a bar under the toolbar with the keyboard in its field; the words
# typed are looked for with the browser's own search and the bar says "1 of 10" (case does not matter); Enter goes to
# the next place, Shift+Enter to the previous, and the bar's two buttons do the same with the real pointer; words
# nothing holds say "No matches"; Escape closes the bar, clears the marks (nothing is left chosen on the page) and
# gives the keyboard back to the page; Ctrl+F again opens it with the last words chosen and found again; and the bar's
# close button closes it. The page is a file with ten places holding the words. Real keys and presses go through the
# window, which is not shown. Needs the release build and python3. PANEL_MODE=window runs it with the page in the
# window's own scene.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
page_run "$here/page_find/steps.json" "file://$here/page_find/page.html"
python3 -I - "$work" <<'PYEOF'
import json, os, struct, sys, zlib, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def marks(name):
    # How many pixels of the page's own place in the window's picture (the column's right half, under the bar) are the browser's find marks: yellow for a place, orange for the one chosen.
    d = (work / f"{name}.png").read_bytes(); at = 8; chunks = []
    while at < len(d):
        n, kind = struct.unpack(">I4s", d[at:at+8]); chunks.append((kind, d[at+8:at+8+n])); at += 12 + n
    w, h, depth, color = struct.unpack(">IIBB", chunks[0][1][:10])
    bpp = {2: 3, 6: 4}[color]
    raw = zlib.decompress(b"".join(c for k, c in chunks if k == b"IDAT"))
    prev, stride, yellow, orange = bytearray(w * bpp), w * bpp, 0, 0
    for y in range(h):
        f = raw[y * (stride + 1)]; line = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0; b = prev[i]; c = prev[i - bpp] if i >= bpp else 0
            if f == 1: line[i] = (line[i] + a) & 255
            elif f == 2: line[i] = (line[i] + b) & 255
            elif f == 3: line[i] = (line[i] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c; pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        prev = line
        if y < 165 or y > 850: continue
        for x in range(884, w):
            r, g, bl = line[x * bpp], line[x * bpp + 1], line[x * bpp + 2]
            if r >= 250 and g >= 250 and bl <= 10: yellow += 1
            elif r >= 250 and 140 <= g <= 160 and 40 <= bl <= 60: orange += 1
    return yellow, orange
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def find(name): return facts(name).get("find") or {}
def title(name): return facts(name).get("title")
o = find("opened")
check(o.get("open") is True and o.get("editing") is True and o.get("text") == "", f"Ctrl+F opens the bar with the keyboard in its field, got {o}")
check(o.get("height", 0) > 0 and o.get("webAt") == 40 + o.get("height"), f"the bar has room under the toolbar and the page is under the bar, got {o}")
t = find("typed")
check(t.get("text") == "needle" and t.get("matches") == 10 and t.get("active") == 1 and t.get("count") == "1 of 10", f"typing the words finds all ten places, case aside, and chooses the first, got {t}")
# (A window that is not shown draws no frames, so the marks are read from the picture in the panel's own scene only.)
drawn = not os.environ.get("PANEL_MODE")
if drawn:
    yellow, orange = marks("typed")
    check(yellow > 1500 and orange > 150, f"the places are marked on the page, the one chosen in orange, got {yellow} yellow and {orange} orange pixels")
check(find("enter").get("count") == "2 of 10", f"Enter goes to the next place, got {find('enter').get('count')!r}")
check(find("enter3").get("count") == "4 of 10", f"two more Enters go to the fourth, got {find('enter3').get('count')!r}")
check(find("shift-enter").get("count") == "3 of 10", f"Shift+Enter goes to the previous place, got {find('shift-enter').get('count')!r}")
check(find("next-button").get("count") == "4 of 10", f"the next button goes to the next place, got {find('next-button').get('count')!r}")
check(find("previous-button").get("count") == "3 of 10", f"the previous button goes to the previous place, got {find('previous-button').get('count')!r}")
n = find("none")
check(n.get("text") == "needlezzz" and n.get("matches") == 0 and n.get("count") == "No matches", f"words nothing holds say so, got {n}")
check(find("again").get("count") == "1 of 10", f"words held again are found again, got {find('again').get('count')!r}")
e = find("escaped")
check(e.get("open") is False and e.get("matches") == 0, f"Escape closes the bar, got {e}")
if drawn:
    check(marks("escaped") == (0, 0), f"Escape clears the marks from the page, got {marks('escaped')} yellow and orange pixels")
check(e.get("pageKeys") is True and e.get("editing") is False, f"the keyboard is the page's again, got {e}")
r = find("reopened")
check(r.get("open") is True and r.get("selected") == "needle" and r.get("matches") == 10 and r.get("editing") is True, f"Ctrl+F again opens the bar with the last words chosen and found, got {r}")
c = find("closed")
check(c.get("open") is False and c.get("height") == 0, f"the close button closes the bar, got {c}")
if drawn:
    check(marks("closed") == (0, 0), f"and clears the marks from the page, got {marks('closed')} yellow and orange pixels")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: Ctrl+F opens the Browser page's find bar, which finds, steps with Enter and its buttons, and closes with Escape")
PYEOF
