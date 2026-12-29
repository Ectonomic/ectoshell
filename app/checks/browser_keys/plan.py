#!/usr/bin/python3 -I
# The two runs of browser_keys.sh, as plans for driver.py: `browser` presses each key in the Browser panel, `shell` the
# same keys with the keyboard in a shell (its writing box, then a program in its terminal). Each action has a name the
# check reads its facts by. It writes the plan (plan.json) and the app's steps (steps.json) into a run's folder.
# Arguments: "browser" or "shell", the run's folder (its "port" file holds the pages' port), and for the shell run the
# program that records what the terminal is sent. PANEL_MODE (window, offscreen) sets how the Browser panel is shown.
import json, os, sys

def press(name, keys, **more): return dict(name=name, press=keys, **more)
def type_(name, text): return dict(name=name, type=text)
def click(name, spot, **more): return dict(name=name, click=spot, **more)
PAGE, LINK = ["page", 400, 300], ["page", 50, 30]
TAKE = "ctrl-f,ctrl-s,ctrl-p,ctrl-l,ctrl-1,f5,ctrl-w,ctrl-t,ctrl-tab"

browser = [
    click("start", PAGE),
    # The page's own keys: scrolling.
    press("space", "space"), press("end", "end"), press("home", "home"), press("pagedown", "pagedown"), press("shift-space", "shift+space"),
    # Page tools.
    press("find", "ctrl+f"), press("find-esc", "esc"),
    press("zoom-in", "ctrl+equal"), press("zoom-out", "ctrl+minus"), press("zoom-plus", "ctrl+shift+equal"), press("zoom-0", "ctrl+0"),
    press("save", "ctrl+s"), press("print", "ctrl+p"),
    press("source", "ctrl+u"), press("source-close", "ctrl+w"),
    # Reloads: a key the page notes first, so a reload is seen as the page forgetting it.
    type_("a1", "a"), press("f5", "f5"), type_("a2", "a"), press("ctrl-r", "ctrl+r"),
    type_("a3", "a"), press("ctrl-shift-r", "ctrl+shift+r"), type_("a4", "a"), press("shift-f5", "shift+f5"),
    # Back and forward.
    press("top", "home"), click("link", LINK), press("back", "alt+left"), press("forward", "alt+right"), press("back2", "alt+left"),
    # The link rules: Ctrl and a press, a middle press (background tabs), Ctrl+Shift and a press (a tab that comes forward).
    click("ctrl-click", LINK, hold="ctrl"), click("middle-click", LINK, button="middle"), click("ctrl-shift-click", LINK, hold="ctrl+shift"),
    # Going between tabs.
    press("ctrl-tab", "ctrl+tab"), press("ctrl-shift-tab", "ctrl+shift+tab"), press("ctrl-pagedown", "ctrl+pagedown"), press("ctrl-pageup", "ctrl+pageup"),
    press("ctrl-2", "ctrl+2"), press("ctrl-9", "ctrl+9"), press("ctrl-1", "ctrl+1"), press("ctrl-8", "ctrl+8"),
    press("alt-2", "alt+2"), press("alt-9", "alt+9"), press("alt-1", "alt+1"),
    press("move-right", "ctrl+shift+pagedown"), press("move-left", "ctrl+shift+pageup"),
    # Closing the first tab, and having it back.
    press("close-first", "ctrl+w"), press("reopen-first", "ctrl+shift+t"), press("close-f4", "ctrl+f4"), press("reopen-f4", "ctrl+shift+t"),
    # A new tab, on a page that keeps keys of its own.
    press("new", "ctrl+t"), type_("take-address", "127.0.0.1:PORT/keys.html?take=" + TAKE), press("take-go", "enter"),
    press("take-find", "ctrl+f"), press("take-l", "ctrl+l"), press("take-f5", "f5"), press("take-1", "ctrl+1"), press("take-s", "ctrl+s"),
    press("take-tab", "ctrl+tab"), press("take-back", "ctrl+shift+tab"), press("take-new", "ctrl+t"), press("take-new-close", "ctrl+w"),
    press("take-close", "ctrl+w"),
    # The address field.
    press("ctrl-l", "ctrl+l"), type_("slow-address", "127.0.0.1:PORT/slow"), press("slow-go", "enter"), press("stop", "esc"),
    press("alt-d", "alt+d"), type_("name", "example"), press("ctrl-enter", "ctrl+enter"),
    press("alt-d2", "alt+d"), type_("other-address", "127.0.0.1:PORT/other.html"), press("alt-enter", "alt+enter"),
    press("alt-d3", "alt+d"), press("address-esc", "esc"),
    press("f6", "f6"), press("f6-again", "f6"),
    click("back-in", PAGE), press("first", "ctrl+1"), press("f11", "f11"), press("f11-again", "f11"),
    press("search", "ctrl+shift+p"), press("search-esc", "esc"),
    click("page-again", PAGE), press("inspect", "f12"),
    # (The inspector is a window of its own, which KWin brings forward.)
    dict(name="raise", **{'raise': True}), click("page-third", PAGE), press("second", "ctrl+2"), press("inspect-second", "ctrl+shift+i"),
]

# Every key above but the window's own (Ctrl+Shift+P) and those that leave the window's shells: with the keyboard in a
# shell, each must reach the shell as it did before the Browser had keys of its own.
SHELL_KEYS = ["ctrl+w", "ctrl+f4", "ctrl+t", "ctrl+tab", "ctrl+shift+tab", "ctrl+1", "ctrl+2", "ctrl+8", "ctrl+9", "alt+1", "alt+9", "ctrl+shift+pageup",
              "ctrl+shift+pagedown", "ctrl+l", "alt+d", "f6", "ctrl+r", "f5", "ctrl+shift+r", "shift+f5", "alt+left", "alt+right", "esc",
              "ctrl+f", "ctrl+equal", "ctrl+minus", "ctrl+shift+equal", "ctrl+0", "ctrl+p", "ctrl+s", "ctrl+u", "f12", "ctrl+shift+i", "f11",
              "ctrl+enter", "alt+enter", "space", "home", "end", "pagedown", "ctrl+g", "f3"]

def shell(recorder):
    # The writing box at the shell's prompt: words in it, then a key.
    run = []
    for n, key in enumerate(SHELL_KEYS):
        run.append(press(f"box-{n}", key, prep=[{"takeFocus": True}, {"draft": "one two three"}]))
    # A program in the terminal that writes down what it is sent; each key, then an x to part one key's bytes from the next.
    run.append(dict(name="program", press="shift", prep=[{"draft": recorder + " OUT/shell.bin"}, {"send": True}, {"wait": 2500}, {"takeFocus": True}]))
    for n, key in enumerate(SHELL_KEYS):
        run += [press(f"key-{n}", key), type_(f"part-{n}", "x")]
    # The window's own keys for its shells, from a shell: a new shell, and going between them.
    run += [press("new-shell", "ctrl+shift+t"), press("shell-back", "ctrl+pageup"), press("shell-on", "ctrl+pagedown")]
    return run

# The app's steps: after each action, its facts, then what readies the next action ("prep"), then a word to the driver.
def steps(plan, work, wait, mode):
    def prep(i): return [json.loads(json.dumps(x).replace("OUT", work)) for x in (plan[i].get("prep", []) if i < len(plan) else [])]
    out = [{"wait": 5000}] + ([{"panelMode": mode}, {"wait": 1500}] if mode else []) + prep(0) + [{"wait": 300}, {"keyFacts": f"{work}/facts-ready.json"}, {"signal": f"{work}/go-start"}]
    for i in range(len(plan)):
        out += [{"waitFile": f"{work}/at-{i}", "timeout": 60000}, {"wait": wait}, {"keyFacts": f"{work}/facts-{i}.json"}]
        out += prep(i + 1) + ([{"wait": 200}] if prep(i + 1) else []) + [{"signal": f"{work}/go-{i}"}]
    return out + [{"quit": True}]

if __name__ == "__main__":
    kind, work = sys.argv[1], sys.argv[2]
    port = open(f"{work}/port").read().strip()
    plan = json.loads(json.dumps(browser if kind == "browser" else shell(sys.argv[3])).replace("PORT", port))
    json.dump(plan, open(f"{work}/plan.json", "w"), indent=0)
    json.dump(steps(plan, work, 500 if kind == "browser" else 250, os.environ.get("PANEL_MODE", "")), open(f"{work}/steps.json", "w"), indent=0)
