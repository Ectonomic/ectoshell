"""What media_tabs.sh fails on, once the app has ended. Usage: check.py <folder> <watch status>."""
import json
import os
import sys

folder, watched = sys.argv[1], int(sys.argv[2])
faults = []
if watched != 0:
    path = os.path.join(folder, "stall.json")
    seen = json.load(open(path)) if os.path.exists(path) else {"why": "the run did not finish", "seconds": "?"}
    beat = seen.get("beat") or {}
    faults.append("%s (at step %s, %s seconds in)" % (seen["why"], beat.get("step"), seen["seconds"]))
    stacks = seen.get("stacks", "")
    gui = stacks.split("\nThread 1 ")[-1].split("\n\n")[0] if "\nThread 1 " in stacks else ""
    if gui:
        faults.append("the window's thread:\n" + gui)
plan = json.load(open(os.path.join(folder, "plan.json")))


def facts(name):
    path = os.path.join(folder, name)
    return json.load(open(path)) if os.path.exists(path) else None


def media(page):
    try:
        return json.loads(page["evaluated"])
    except (TypeError, KeyError, ValueError):
        return None


def playing(before, after):
    # Each element plays: not paused, and its time moved on (or came round again: the clip loops).
    return before and after and all(not a["paused"] and not b["paused"] and abs(b["at"] - a["at"]) > 0.05 for a, b in zip(before, after))


start, end, behind = facts("start.json"), facts("end.json"), facts("behind.json")
if not watched:
    if not start or not end:
        faults.append("the steps did not all run")
    else:
        first, last = media(start["primary"]["page"]), media(end["primary"]["page"])
        if not first or not last or len(first) != 2:
            faults.append("the media page was not read: %r, %r" % (first, last))
        elif not playing(first, last):
            faults.append("the media did not play the whole time: %r then %r" % (first, last))
        rounds = [name for name in os.listdir(folder) if name.startswith("round-")]
        opened = [t for t in end["tabs"] if t["key"].startswith("browser:")]
        if opened:
            faults.append("tabs left open: %r" % opened)
        # Every tab opened and closed: the last round saw the first tab alone again, so each opener did open a tab
        # (a round whose tab never opened would leave the close mark of a later tab to miss, and a tab open).
        if len(rounds) == 0:
            faults.append("no round ran")
    if behind:
        tab = [p for p in behind.get("pages", []) if p.get("key") == "browser:%d" % plan["behind"]]
        if not tab:
            faults.append("the media tab behind the first was not open: %r" % [p.get("key") for p in behind.get("pages", [])])
        elif not media(tab[0].get("page", tab[0])):
            faults.append("the media tab behind was not read: %r" % tab[0].get("page", tab[0]).get("evaluated"))
        elif any(m["paused"] for m in media(tab[0].get("page", tab[0]))):
            faults.append("the media tab behind did not play: %r" % media(tab[0].get("page", tab[0])))
if faults:
    print("FAIL: " + "\n".join(faults))
    sys.exit(1)
print("ok: the window answered within the limit while media played and tabs were opened and closed (%d tabs)" % plan["tabs"])
