#!/usr/bin/env bash
# Check: the Browser page's color input. A page from a file has a color input holding #112233 and counts the `input`
# and `change` events it sends; real presses and keys go through the window, which is not shown. It fails unless: a
# press on the input puts a card over the page (the app's own, not Qt's dialog, which would print messages) that shows
# the color held now (in its field, chosen, and in a preview), a dozen swatches, OK and Cancel; the color typed with Enter
# reaches the page (the input's value, `input`, then `change`); the card opens on the color the input holds now; a
# swatch pressed sets the field and the preview and OK sends it; words that are no color keep the card open and mark
# the field, and Escape cancels with the page left as it was; three digits with no "#" are a color too; and Cancel does
# not change the page. Needs the release build and python3. PANEL_MODE=window runs it with the page in the window's own
# scene.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
page_run "$here/page_color/steps.json" "file://$here/page_color/page.html"
python3 -I - "$work" <<'PYEOF'
import json, os, sys, pathlib, re
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def color(name): return facts(name).get("color") or {}
def title(name): return facts(name + "-page").get("title", "")
def seen(name):
    m = re.fullmatch(r"c=(#[0-9a-f]{6}) input=(\d+) change=(\d+)", title(name))
    return (m.group(1), int(m.group(2)), int(m.group(3))) if m else None
o = color("opened")
check(o.get("asking") is True and o.get("text") == "#112233" and o.get("selected") == "#112233" and o.get("previewColor") == "#112233" and o.get("swatches") == 12 and o.get("keys") is True,
      f"a press on the input puts the card up with the color held in its field, chosen, and in the preview, a dozen swatches and the keyboard, got {o}")
check(color("typing").get("text") == "#00aa00" and color("typing").get("previewColor") == "#00aa00", f"typing replaces the color and the preview follows, got {color('typing')}")
# (A page in the scene of a window that is not shown draws no frames, and its `change` event comes a press late there: the
# events are counted in the panel's own scene, and in the window's scene the value and the `input` events are.)
strict = not os.environ.get("PANEL_MODE")
t = seen("typed")
check(color("typed").get("asking") is False and t is not None and t[0] == "#00aa00" and t[1] >= 1 and (not strict or t[2] == 1), f"Enter sends the color to the page: its value, `input` and `change`, got {title('typed')!r}")
check(color("reopened").get("text") == "#00aa00", f"the card opens on the color the input holds now, got {color('reopened').get('text')!r}")
check(color("swatch").get("text") == "#ef4444" and color("swatch").get("previewColor") == "#ef4444", f"a swatch sets the field and the preview, got {color('swatch')}")
p = seen("pressed-ok")
check(color("pressed-ok").get("asking") is False and p is not None and p[0] == "#ef4444" and (not strict or p[2] == 2), f"OK sends the swatch's color to the page, got {title('pressed-ok')!r}")
b = color("bad")
check(b.get("asking") is True and b.get("wrong") is True and b.get("held") == "", f"words that are no color keep the card open and mark the field, got {b}")
c = seen("cancelled")
check(color("cancelled").get("asking") is False and c is not None and p is not None and c[:2] == p[:2] and (not strict or c[2] == 2), f"Escape cancels and leaves the page as it was, got {title('cancelled')!r}")
s = seen("short")
check(s is not None and s[0] == "#00ff00" and s[1] == (p[1] + 1 if p else 0) and (not strict or s[2] == 3) and s[2] >= 1, f"three digits with no # are a color, got {title('short')!r}")
k = seen("cancel-button")
check(color("cancel-button").get("asking") is False and k is not None and s is not None and k[:2] == s[:2] and (not strict or k[2] == 3), f"the Cancel button leaves the page as it was, got {title('cancel-button')!r}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the color input's card shows the color held, takes a hex value or a swatch and sends it to the page")
PYEOF
