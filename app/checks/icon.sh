#!/usr/bin/env bash
# Check: the icon the app's windows carry is the mark in a terminal's box, as drawn in design/mark/ectoshell-app.svg
# (on Wayland the desktop is handed this icon with each window; without it the taskbar shows a stand-in). The
# app saves the icon it holds, and the picture is read here: the box's corner, its screen, and the mark's lime
# inside. Shows no window. Needs the release build and python3. Set KEEP=<folder> to keep the picture.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/icon/steps.json" > "$work/steps.json"
(cd "$work" && ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 60 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" "$here/../../design/mark/ectoshell-app.svg" <<'PYEOF'
import sys, pathlib, re, struct, zlib
work, drawing = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]).read_text()
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def pixels(path):
    d = path.read_bytes(); at = 8; chunks = []
    while at < len(d):
        n, kind = struct.unpack(">I4s", d[at:at+8]); chunks.append((kind, d[at+8:at+8+n])); at += 12 + n
    w, h, depth, color = struct.unpack(">IIBB", chunks[0][1][:10])
    bpp = {2: 3, 6: 4}[color]
    raw = zlib.decompress(b"".join(c for k, c in chunks if k == b"IDAT"))
    rows, prev, stride = [], bytearray(w * bpp), w * bpp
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
        rows.append(line); prev = line
    def at(x, y):
        p = rows[y][x * bpp:(x + 1) * bpp]
        return (p[0], p[1], p[2], p[3] if bpp == 4 else 255)
    return w, h, at
picture = work / "icon.png"
if not picture.exists():
    print("FAILED\n - the app holds no window icon to save"); sys.exit(1)
w, h, at = pixels(picture)
check((w, h) == (128, 128), f"the icon is drawn at the size asked for, got {w} by {h}")
# The colors come from the drawing itself: the screen's fill and the mark's two limes.
screen = re.search(r'<rect x="5.5"[^>]*fill="#([0-9a-f]{6})"', drawing)
limes = re.findall(r'stop-color="#(c8f22e|9be012)"', drawing)
check(screen is not None and len(limes) == 2, "the drawing has a screen and the mark's lime")
def rgb(hexed): return tuple(int(hexed[i:i+2], 16) for i in (0, 2, 4))
def near(a, b, by): return all(abs(x - y) <= by for x, y in zip(a[:3], b))
unit = w / 64
def point(x, y): return at(int(x * unit), int(y * unit))
corner, edge, glass, mark, outside, above = point(8, 8), point(32, 4), point(9.5, 12), point(32, 20), point(1, 1), point(32, 11)
check(outside[3] == 0, f"outside the box nothing is drawn, got {outside}")
check(corner[3] == 255 and max(corner[:3]) < 110, f"the box's rounded corner is there, dark and solid (the bare mark has nothing there), got {corner}")
check(edge[3] == 255 and max(edge[:3]) < 110, f"the box's top edge is there, got {edge}")
if screen: check(glass[3] == 255 and near(glass, rgb(screen.group(1)), 6), f"the screen is its own dark, #{screen.group(1)}, got {glass}")
check(mark[3] == 255 and mark[1] > 200 and mark[0] > 140 and mark[2] < 90, f"the mark's lime is inside the box, got {mark}")
# The mark takes 0.609 of the box's width, so there is screen above it; up to 24 pixels the bolder drawing with a larger mark is used.
if screen: check(near(above, rgb(screen.group(1)), 6), f"above the mark there is screen: the mark is not drawn larger than its share of the box, got {above}")
row = [at(x, int(32 * unit)) for x in range(w)]
lime = [x for x, p in enumerate(row) if p[3] == 255 and p[1] > 200 and p[2] < 90]
box = [x for x, p in enumerate(row) if p[3] > 128]
if lime and box:
    # The row through the middle crosses the mark a little inside its widest; the drawing's own number is 0.609.
    share = (lime[-1] - lime[0] + 1) / (box[-1] - box[0] + 1)
    check(0.52 <= share <= 0.62, f"the mark is about 0.6 of the box's width across its middle, got {share:.3f}")
small = work / "icon-16.png"
if small.exists():
    sw, sh, sat = pixels(small)
    top = sat(8, 2)
    check((sw, sh) == (16, 16) and top[1] > 150 and top[1] > top[2] + 60, f"at 16 pixels the bolder drawing is used, its mark reaching near the top, got {sw} by {sh} with {top}")
else:
    check(False, "the app saved no icon at 16 pixels")
log = [l for l in (work / "app.log").read_text().splitlines() if l.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the app's windows carry the mark in a terminal's box as their icon, the mark at about 0.6 of the box's width, with the bolder drawing at 16 pixels")
PYEOF
