"""The steps of media_tabs.sh: media playing in the Browser panel while tabs are opened and closed in every way a
person or a site opens them. Usage: steps.py <folder> <rounds>. Writes <folder>/steps.json."""
import json
import sys

out, rounds = sys.argv[1], int(sys.argv[2])
CTRL = 0x04000000
KEY_1, KEY_T, KEY_W, ESCAPE = 0x31, 0x54, 0x57, 0x01000000
# Where the page's controls are, in the panel's pixels (the page starts under the panel's 40 pixel bar).
PLAY, OPEN, BLANK = (150, 70), (150, 140), (150, 210)
MEDIA = "JSON.stringify([...document.querySelectorAll('video, audio')].map(m => ({ paused: m.paused, at: m.currentTime })))"


def press(at, button=1, modifiers=0, after=250):
    x, y = at
    return [{"hostPointer": [0, x, y], "wait": 50}, {"hostPointer": [1, x, y, button, modifiers], "wait": 40},
            {"hostPointer": [2, x, y, button, modifiers], "wait": after}]


def key(k, modifiers=0, after=400):
    return [{"winKey": [k, modifiers, ""], "wait": after}]


def close_mark(n, after=400):
    return [{"colPointer": [kind, "close:browser:%d" % n, 20], "wait": wait} for kind, wait in ((0, 60), (1, 40), (2, after))]


steps = [{"wait": 4000}, {"heartbeat": out + "/heartbeat.json"}] + press(PLAY, after=1500)
steps += [{"tabEval": ["browser", MEDIA], "wait": 400}, {"tabFacts": out + "/start.json"}]
tab = 0  # the number of the last tab opened (each tab is browser:<n>, counted from 1)
for i in range(rounds):
    # A link opened behind the page (a middle press), and that tab closed again by its mark.
    steps += press(BLANK, button=4, after=300)
    tab += 1
    steps += close_mark(tab)
    if i % 10 == 9:
        # A target=_blank link and window.open from a press, each in a tab in front; Ctrl+T, a new tab and its
        # address field. Each is closed with Ctrl+W, and Ctrl+1 is the first tab again.
        for opener in ("blank", "open", "ctrlt"):
            steps += press(BLANK if opener == "blank" else OPEN, after=600) if opener != "ctrlt" else key(KEY_T, CTRL, after=600) + key(ESCAPE, after=200)
            tab += 1
            steps += key(KEY_W, CTRL, after=300) + key(KEY_1, CTRL, after=300)
    steps += [{"tabFacts": out + "/round-%03d.json" % i, "wait": 20}]
# Media in a tab behind: a second media page opened in front, played, and left playing while the first tab is in
# front again and tabs open and close.
steps += press(OPEN, after=2500)
tab += 1
behind = tab
steps += press(PLAY, after=1000) + key(KEY_1, CTRL, after=500)
for _ in range(10):
    steps += press(BLANK, button=4, after=300)
    tab += 1
    steps += close_mark(tab)
steps += [{"tabEval": [ "browser:%d" % behind, MEDIA], "wait": 400}, {"tabFacts": out + "/behind.json"}]
# The tab that plays is closed while the first tab plays in front.
steps += close_mark(behind, after=1000)
steps += [{"tabEval": ["browser", MEDIA], "wait": 400}, {"tabFacts": out + "/end.json"}, {"quit": True}]
json.dump({"tabs": tab, "behind": behind, "steps": len(steps)}, open(out + "/plan.json", "w"))
json.dump(steps, open(out + "/steps.json", "w"), indent=0)
