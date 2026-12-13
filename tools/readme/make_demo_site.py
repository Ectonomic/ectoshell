#!/usr/bin/env python3
# Makes the made-up project the README's animated pictures are recorded in: a small bakery's website in a git
# repository of its own, with a picture and a short video. Usage: make_demo_site.py <folder> (the folder is emptied).
import os, shutil, subprocess, sys
from PIL import Image, ImageDraw, ImageFont

site = sys.argv[1]
shutil.rmtree(site, ignore_errors=True)
os.makedirs(os.path.join(site, "assets", "css"))
os.makedirs(os.path.join(site, "assets", "media"))

def font(size, bold=False):
    for name in (["DejaVuSans-Bold.ttf"] if bold else ["DejaVuSans.ttf"]):
        for root in ("/usr/share/fonts", "/usr/share/fonts/dejavu-sans-fonts", "/usr/share/fonts/truetype/dejavu"):
            path = os.path.join(root, name)
            if os.path.exists(path):
                return ImageFont.truetype(path, size)
    return ImageFont.load_default()

# The hero picture: a warm gradient with soft shapes and the bakery's name.
w, h = 1600, 900
hero = Image.new("RGB", (w, h))
px = hero.load()
for y in range(h):
    for x in range(w):
        t, u = y / h, x / w
        px[x, y] = (int(120 + 100 * t + 20 * u), int(70 + 60 * t), int(40 + 30 * (1 - t) + 20 * u))
draw = ImageDraw.Draw(hero, "RGBA")
for cx, cy, r, color in [(1180, 300, 260, (255, 220, 160, 70)), (420, 640, 330, (255, 160, 90, 50)), (900, 760, 180, (250, 240, 200, 60))]:
    draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=color)
# The page lays its own words over the picture, so it gets the picture before the words are drawn on it.
hero.save(os.path.join(site, "assets", "media", "shop.jpg"), quality=88)
draw.text((120, 360), "Fernbrook", font=font(150, True), fill=(255, 250, 242))
draw.text((126, 540), "Bread, cakes and coffee", font=font(46), fill=(255, 240, 225))
hero.save(os.path.join(site, "assets", "media", "hero.jpg"), quality=88)

# A tour of the shop: six seconds of moving color, with no sound track.
subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                "gradients=s=1280x720:c0=0x5a3418:c1=0xf2b36b:c2=0xfff1dc:x0=0:y0=0:x1=1280:y1=720:speed=0.02:d=6:r=30",
                "-pix_fmt", "yuv420p", "-c:v", "libx264", "-an", os.path.join(site, "assets", "media", "tour.mp4")], check=True)

open(os.path.join(site, "index.html"), "w").write("""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Fernbrook Bakery</title>
  <link rel="stylesheet" href="assets/css/site.css">
</head>
<body>
  <header class="hero">
    <img src="assets/media/shop.jpg" alt="">
    <div class="hero-copy">
      <h1>Fernbrook</h1>
      <p>Bread, cakes and coffee, baked on Mill Street since 1998.</p>
      <a class="order" href="order.html">Order</a>
    </div>
  </header>
  <main>
    <section class="work">
      <h2>This week</h2>
      <ul>
        <li>Sourdough with rye and caraway</li>
        <li>Pear and almond tart</li>
        <li>Cardamom buns, Saturday only</li>
      </ul>
    </section>
  </main>
</body>
</html>
""")
open(os.path.join(site, "order.html"), "w").write("""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Order for pickup - Fernbrook Bakery</title>
  <link rel="stylesheet" href="assets/css/site.css">
</head>
<body>
  <main>
    <h1>Order for pickup</h1>
    <p>Order by 6 pm and collect from Mill Street after 8 the next morning.</p>
    <form class="pickup">
      <label>Sourdough with rye and caraway <input type="number" min="0" value="1"></label>
      <label>Pear and almond tart <input type="number" min="0" value="0"></label>
      <label>Cardamom buns <input type="number" min="0" value="4"></label>
      <label>Name <input type="text" placeholder="Your name"></label>
      <button class="order" type="button">Place order</button>
    </form>
  </main>
</body>
</html>
""")
open(os.path.join(site, "assets", "css", "site.css"), "w").write("""body { margin: 0; font: 17px/1.5 Georgia, serif; background: #1d140d; color: #fff8ef; }
.hero { position: relative; min-height: 70vh; display: grid; align-items: end; }
.hero img { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; }
.hero-copy { position: relative; padding: 48px; max-width: 34rem; }
.hero h1 { font-size: 64px; margin: 0; }
.order { display: inline-block; padding: 10px 18px; border-radius: 999px; background: #fff1dc; color: #3a2210;
         text-decoration: none; font-weight: 600; width: 6rem; text-align: center; }
main { padding: 48px; }
.pickup { display: grid; gap: 14px; max-width: 26rem; }
.pickup label { display: flex; justify-content: space-between; gap: 16px; align-items: center; }
.pickup input { font: inherit; width: 9rem; padding: 6px 10px; border-radius: 8px; border: 1px solid #6b4a30;
                background: #2a1d13; color: inherit; }
.pickup button { border: 0; width: auto; cursor: pointer; font: inherit; font-weight: 600; justify-self: start; }
""")
# A week of sales, made up, for the chart.
days = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
sold = {"Sourdough": [34, 29, 31, 38, 46, 61, 52], "Pear tart": [8, 11, 9, 12, 15, 22, 19], "Cardamom buns": [0, 0, 0, 0, 0, 84, 0]}
with open(os.path.join(site, "sales.csv"), "w") as f:
    f.write("day,item,sold\n")
    for i, day in enumerate(days):
        for item, counts in sold.items():
            f.write(f"{day},{item},{counts[i]}\n")
git = lambda *a: subprocess.run(["git", "-c", "user.name=Fernbrook", "-c", "user.email=web@fernbrook.example", *a], cwd=site, check=True,
                                capture_output=True)
git("init", "-q", "-b", "main")
git("add", "-A")
git("commit", "-q", "-m", "The bakery's site")
print("made", site)
