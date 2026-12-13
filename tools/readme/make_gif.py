#!/usr/bin/env python3
# Turns the window's pictures that the test driver's `record` step saved into an animated GIF: draws the pointer
# where `frames.json` says it stood (a hidden window's picture has none), keeps each picture on screen as long as it
# really was, drops pictures that show nothing new, and scales the result down.
# Usage: make_gif.py <frames folder> <out.gif> [width] [speed]  (speed 1.5 plays it half as fast again)
import json, os, subprocess, sys, tempfile
from PIL import Image, ImageChops, ImageDraw

frames, out = sys.argv[1], sys.argv[2]
width = int(sys.argv[3]) if len(sys.argv) > 3 else 1200
speed = float(sys.argv[4]) if len(sys.argv) > 4 else 1.0
told = json.load(open(os.path.join(frames, "frames.json")))
told = [dict(f, n=i + 1, ms=f["ms"] / speed) for i, f in enumerate(told)]

def arrow(draw, x, y, s, down):
    # The pointer's usual arrow, white with a dark edge, a little smaller while pressed.
    k = s * (0.86 if down else 1.0)
    shape = [(0, 0), (0, 17), (4.5, 13), (7.5, 20), (10, 19), (7, 12.2), (12.5, 12.2)]
    pts = [(x + px * k, y + py * k) for px, py in shape]
    draw.polygon(pts, fill=(255, 255, 255), outline=(20, 20, 24))
    draw.line(pts + [pts[0]], fill=(20, 20, 24), width=max(1, round(k)))

kept = []
previous = None
with tempfile.TemporaryDirectory() as tmp:
    for i, f in enumerate(told):
        picture = Image.open(os.path.join(frames, f"{f['n']:05d}.png")).convert("RGB")
        scale = picture.width / 1440.0
        if f["x"] >= 0:
            draw = ImageDraw.Draw(picture)
            if f["down"]:
                r = 14 * scale
                draw.ellipse([f["x"] * scale - r, f["y"] * scale - r, f["x"] * scale + r, f["y"] * scale + r], outline=(200, 242, 46), width=round(3 * scale))
            arrow(draw, f["x"] * scale, f["y"] * scale, 1.25 * scale, f["down"])
        picture = picture.resize((width, round(picture.height * width / picture.width)), Image.LANCZOS)
        if previous is not None and ImageChops.difference(picture, previous).getbbox() is None:
            continue
        path = os.path.join(tmp, f"{len(kept):05d}.png")
        picture.save(path)
        kept.append([path, f["ms"]])
        previous = picture
    # Each picture lasts until the next one was taken; the last holds two seconds.
    lines = []
    for i, (path, ms) in enumerate(kept):
        nxt = kept[i + 1][1] if i + 1 < len(kept) else ms + 2000
        lines.append(f"file '{path}'\nduration {max(0.02, (nxt - ms) / 1000):.3f}")
    lines.append(f"file '{kept[-1][0]}'")
    listing = os.path.join(tmp, "list.txt")
    open(listing, "w").write("\n".join(lines) + "\n")
    palette = os.path.join(tmp, "palette.png")
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "concat", "-safe", "0", "-i", listing,
                    "-vf", "palettegen=max_colors=200:stats_mode=diff", palette], check=True)
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "concat", "-safe", "0", "-i", listing, "-i", palette,
                    "-lavfi", "paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle", "-loop", "0", out], check=True)
print(f"{out}: {len(kept)} pictures from {len(told)}, {os.path.getsize(out) // 1024} KB")
