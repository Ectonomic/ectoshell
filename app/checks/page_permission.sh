#!/usr/bin/env bash
# Check: a site's request for a permission is asked, answered and remembered. A page served from this machine has a
# button for each kind of request; the real pointer and keys go through the window, which is not shown. It fails
# unless: a request for the person's place, camera and clipboard each put a card over the page that names the site
# that asks (its host and port) and what for, in plain words, with Allow and Block; Escape and the Block button
# answer no and the page gets "denied" (nothing of the machine is used: the camera, the place and the clipboard are
# never reached); a request for the machine's font list answered with Enter gives the page the list; the same
# request again, and the place after a reload, is answered from what was said and asks nothing; a request for
# notifications is blocked with no card; and a request still waiting when the page reloads is taken back and its card
# closes. Needs the release build and python3. PANEL_MODE=window runs it with the page in the window's own scene.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
mkdir -p "$work/served"
cp "$here/page_permission/page.html" "$work/served/page.html"
serve "$work/served"
python3 -I - "$work/gen.json" <<'PYEOF'
import json, sys
ESC, ENTER, F5 = 16777216, 16777220, 16777268
steps = [{"wait": 3500}]
def press(index, wait=900):
    y = 70 + 70 * index
    steps.extend([{"hostPointer": [0, 150, y], "wait": 100}, {"hostPointer": [1, 150, y], "wait": 60}, {"hostPointer": [2, 150, y], "wait": wait}])
def look(name):
    steps.extend([{"pageFacts": f"OUT/{name}.json"}, {"panelProps": [f"OUT/{name}-page.json", ["title"]]}])
def key(k, wait=900): steps.append({"panelKey": [k, 0, ""], "wait": wait})
press(0);  look("geo-asked");   key(ESC);  look("geo-blocked")
press(0, 700);                  look("geo-again")
press(1);  look("cam-asked");   steps.append({"pageButton": "permissionBlock", "wait": 900}); look("cam-blocked")
press(2);  look("clip-asked");  key(ESC);  look("clip-blocked")
press(3, 900);                  look("notify")
press(4);  look("fonts-asked"); key(ENTER); look("fonts-allowed")
press(4, 700);                  look("fonts-again")
press(5);  look("mic-asked");   key(F5, 2000); look("mic-withdrawn")
press(0, 700);                  look("geo-after-reload")
press(1, 800);                  look("cam-after-reload")
steps.append({"quit": True})
json.dump(steps, open(sys.argv[1], "w"), indent=1)
PYEOF
page_run "$work/gen.json" "http://127.0.0.1:$port/page.html"
python3 -I - "$work" "$port" <<'PYEOF'
import json, os, sys, pathlib
work = pathlib.Path(sys.argv[1]); port = sys.argv[2]
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def asked(name): return facts(name).get("permission") or {}
def title(name): return facts(name + "-page").get("title")
site = f"127.0.0.1:{port} wants to"
for name, words in (("geo-asked", "Know where you are"), ("cam-asked", "Use your camera"), ("clip-asked", "Read what you have copied"), ("fonts-asked", "See the fonts installed on this computer"), ("mic-asked", "Use your microphone")):
    p = asked(name)
    check(p.get("asking") is True and p.get("who") == site and p.get("words") == words and p.get("yes") == "Allow" and p.get("no") == "Block" and p.get("keys") is True,
          f"a request puts a card over the page that names the site and what for, with Allow and Block and the keyboard, got {p}")
check(asked("geo-blocked").get("asking") is False and title("geo-blocked") == "geo:code1", f"Escape blocks the place and the page gets 'denied', got {asked('geo-blocked').get('asking')} and {title('geo-blocked')!r}")
check(asked("geo-again").get("asking") is False and title("geo-again") == "geo:code1", f"the same request again is answered from what was said, got {asked('geo-again').get('asking')} and {title('geo-again')!r}")
# (The page's own error for a camera that was refused is one of two, by whether a device is found first; what matters is that it is an error, not a stream, and that the answer is kept.)
check(asked("cam-blocked").get("asking") is False and title("cam-blocked") in ("cam:NotAllowedError", "cam:AbortError") and asked("geo-after-reload").get("held", {}).get(f"http://127.0.0.1:{port} 2") is False,
      f"the Block button blocks the camera and the answer is kept, got {title('cam-blocked')!r} and {asked('geo-after-reload').get('held')}")
check(asked("clip-blocked").get("asking") is False and title("clip-blocked") == "clip:NotAllowedError", f"Escape blocks reading the clipboard, got {title('clip-blocked')!r}")
check(asked("notify").get("asking") is False and title("notify") == "notify:denied", f"notifications are blocked with no card, got {asked('notify').get('asking')} and {title('notify')!r}")
check(asked("fonts-allowed").get("asking") is False and title("fonts-allowed") == "fonts:listed", f"Enter allows and the page gets the list, got {title('fonts-allowed')!r}")
check(asked("fonts-again").get("asking") is False and title("fonts-again") == "fonts:listed", f"an allowed request asks nothing the second time, got {asked('fonts-again').get('asking')} and {title('fonts-again')!r}")

check(asked("mic-withdrawn").get("asking") is False and asked("mic-withdrawn").get("waiting") == 0, f"a request still waiting when the page reloads is taken back and the card closes, got {asked('mic-withdrawn')}")
check(asked("geo-after-reload").get("asking") is False and asked("geo-after-reload").get("held", {}).get(f"http://127.0.0.1:{port} 8") is False, f"what was said is kept after a reload, got {asked('geo-after-reload')}")
# (A page in the scene of a window that is not shown draws no frames, and a page that has just reloaded takes no press there.)
if not os.environ.get("PANEL_MODE"):
    check(title("geo-after-reload") == "geo:code1", f"and a request after a reload is answered from it, got {title('geo-after-reload')!r}")
    # (The browser asks for the camera afresh for each page it loads: what the person said is kept here, not there.)
    check(asked("cam-after-reload").get("asking") is False and title("cam-after-reload") in ("cam:NotAllowedError", "cam:AbortError"), f"the camera, which the browser asks about for each page, is answered from what was said, got {asked('cam-after-reload').get('asking')} and {title('cam-after-reload')!r}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a site's request for a permission is asked on a card, answered with Allow or Block, and remembered; notifications are blocked")
PYEOF
