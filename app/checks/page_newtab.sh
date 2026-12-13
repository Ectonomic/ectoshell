#!/usr/bin/env bash
# Check: a link or a script that asks for a new tab opens a Browser tab in the same column, and the page stays as it was.
# A page served from this machine has a link with target="_blank", a plain link for a middle press, a Ctrl press and the
# page's menu, a button that calls window.open from a press, a button that calls window.open with no address, and a script
# that opens a window by itself a moment after the page loads. The real pointer presses them through the window, which is
# not shown. It fails unless: the target="_blank" link and window.open from a press each open a tab beside the page (named for
# the page's title) that comes forward and takes the keyboard from the page; a middle press and a Ctrl press open tabs that do
# not take the column or the keyboard; "Open link in new tab" is in the link's menu and opens one behind the page too; tabs
# stand after the ones already opened from the page, in the order they were asked for; the window.open with no address and
# the window the page opened by itself open nothing; the page itself is never taken to the new address; and a tab can be
# chosen from the bar and closed from its mark, which lets its page go. Needs the release build and python3. PANEL_MODE=window
# runs it with the page in the window's own scene.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
mkdir -p "$work/served"
cp "$here/page_newtab/served/page.html" "$work/served/page.html"
for each in a b d e auto; do printf '<!doctype html>\n<title>Page %s</title>\n<p>The page %s.</p>\n' "$each" "$each" > "$work/served/$each.html"; done
serve "$work/served"
page_run "$here/page_newtab/steps.json" "http://127.0.0.1:$port/page.html"
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def keys(f): return [t["key"] for t in f.get("tabs", [])]
def names(f): return [t["name"] for t in f.get("tabs", [])]
def ends(page, tail): return str(page.get("address", "")).endswith(tail)
page_at = lambda f, tail: next((p for p in f.get("pages", []) if ends(p, tail)), None)

t1 = facts("t1-blank")
check(keys(t1) == ["processes", "browser", "browser:1"], f"a target=_blank link opens a tab after the page, got {keys(t1)}")
check(t1.get("panel") == "browser:1", f"and it comes forward, got {t1.get('panel')!r}")
check(t1.get("keysIn") == "browser:1", f"and takes the keyboard from the page, got {t1.get('keysIn')!r}")
check(names(t1)[-1:] == ["Page a"], f"and is named for the page's title, got {names(t1)}")
check(ends(t1.get("primary") or {}, "/page.html") and (t1.get("primary") or {}).get("title") == "The opener", f"the page itself stays where it was, got {t1.get('primary')}")
check(len(t1.get("pages", [])) == 1 and ends(t1["pages"][0], "/a.html"), f"the tab holds the link's page, got {t1.get('pages')}")
check(bool((t1.get("pages") or [{}])[0].get("page", {}).get("tab")), "and the tab's page knows it is a tab (it does not go full screen)")

t2 = facts("t2-middle")
check(keys(t2) == ["processes", "browser", "browser:1", "browser:2"] and page_at(t2, "/b.html") is not None, f"a middle press opens a tab after the others from the page, got {keys(t2)}")
check(t2.get("panel") == "browser" and t2.get("keysIn") == "browser", f"and it does not take the column or the keyboard, got {t2.get('panel')!r} {t2.get('keysIn')!r}")

t3 = facts("t3-ctrl")
check(keys(t3) == ["processes", "browser", "browser:1", "browser:2", "browser:3"], f"Ctrl and a press opens another, got {keys(t3)}")
check(t3.get("panel") == "browser" and t3.get("keysIn") == "browser", f"and it stays behind too, got {t3.get('panel')!r} {t3.get('keysIn')!r}")

t4 = facts("t4-script")
check(keys(t4) == ["processes", "browser", "browser:1", "browser:2", "browser:3", "browser:4"] and page_at(t4, "/d.html") is not None, f"window.open from a press opens a tab, got {keys(t4)}")
check(t4.get("panel") == "browser:4" and t4.get("keysIn") == "browser:4", f"and it comes forward with the keyboard, got {t4.get('panel')!r} {t4.get('keysIn')!r}")

menu = [i.get("key") for i in facts("menu").get("items") or []]
check(menu[:4] == ["openLink", "openTab", "outside", "copyLink"], f"the link's menu offers Open link in new tab, got {menu}")
t5 = facts("t5-menu")
check(len(t5.get("pages", [])) == 5 and page_at(t5, "/e.html") is not None, f"Open link in new tab opens the link's page, got {[p.get('address') for p in t5.get('pages', [])]}")
check(t5.get("panel") == "browser" and t5.get("keysIn") == "browser", f"behind the page, got {t5.get('panel')!r} {t5.get('keysIn')!r}")

t6 = facts("t6-empty")
check(len(t6.get("pages", [])) == 5, f"window.open with no address opens nothing, got {len(t6.get('pages', []))} tabs")
every = [p.get("address", "") for f in (t1, t2, t3, t4, t5, t6) for p in f.get("pages", [])]
check(not any("auto.html" in a for a in every), "and a window the page opens by itself opens nothing")
check(all(ends(f.get("primary") or {}, "/page.html") for f in (t1, t2, t3, t4, t5, t6)), "the page is never taken to a new address")

t7 = facts("t7-picked")
check(t7.get("panel") == "browser:1", f"a tab is chosen from the bar, got {t7.get('panel')!r}")
t8 = facts("t8-closed")
check("browser:1" not in keys(t8) and all(p.get("key") != "browser:1" for p in t8.get("pages", [])) and len(t8.get("pages", [])) == 4,
      f"a tab closes from its mark and its page goes, got {keys(t8)} {[p.get('key') for p in t8.get('pages', [])]}")
check(t8.get("panel") in keys(t8), f"and the panel showing is one that is open, got {t8.get('panel')!r}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: links and scripts that ask for a new tab open Browser tabs beside the page, in the background for a middle or Ctrl press and the menu, in front otherwise")
PYEOF
