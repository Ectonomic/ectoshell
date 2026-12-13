#!/usr/bin/env bash
# Check: a page can be saved as a PDF, by Print on a desktop with no print service and by the menu. A page of 180 lines
# served from this machine is printed with Ctrl+P (the real key through the window), again, and from the page's menu
# ("Print"); the window is not shown, and the app asks no print service (a run driven by a script asks none unless it
# is told to, so no dialog opens). It fails unless each print writes a PDF of the whole page (more than one sheet) into
# the Downloads folder of the check's own home folder, named for the page's title, a file already there under that name
# is left as it was and each next print gets a name of its own, the panel's foot says "Saved <name> to Downloads" each
# time, and the menu offers Print with its key. A Browser with no page offers it switched off, and Ctrl+P there prints
# nothing. A second run has the Downloads folder missing altogether: the print makes it. Sending a page to a printer is
# page_print_dialog.sh's. The person's own Downloads folder is never used. Needs the release build and python3.
# PANEL_MODE=window runs it with the page in the window's own scene.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
mkdir -p "$work/served" "$work/home/Downloads"
cp "$here/page_print/page.html" "$work/served/page.html"
printf 'Mine, already here.\n' > "$work/home/Downloads/Print me 100%.pdf"
serve "$work/served"
page_run "$here/page_print/steps.json" "http://127.0.0.1:$port/page.html"
cp "$work/app.log" "$work/app-page.log"
ls "$work/home/Downloads" > "$work/after-page.txt"
for each in first second third menu; do cp "$work/$each.json" "$work/p1-$each.json"; done
page_run "$here/page_print/blank.json" ""
cp "$work/app.log" "$work/app-blank.log"
ls "$work/home/Downloads" > "$work/after-blank.txt"
rm -rf "$work/home/Downloads"
page_run "$here/page_print/steps.json" "http://127.0.0.1:$port/page.html"
cp "$work/app.log" "$work/app-fresh.log"
mkdir -p "$work/fresh" && mv "$work/home/Downloads" "$work/fresh/Downloads" 2>/dev/null || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib, re
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def said(name, prefix="p1-"): return (facts(prefix + name).get("claude") or {}).get("foot", "")
after_page = (work / "after-page.txt").read_text().splitlines()
made = sorted(n for n in after_page if n != "Print me 100%.pdf")
check("Print me 100%.pdf" in after_page, "the file already there is still there")
check(len(made) == 3, f"three prints make three files beside it, got {made}")
check(all(n.startswith("Print me 100%") and n.endswith(".pdf") and "/" not in n for n in made), f"each is named for the page's title, got {made}")
check(len(set(made)) == 3, "each is under a name of its own")
for name in ("first", "second", "third"):
    foot = said(name)
    check(foot.startswith("Saved Print me 100%") and foot.endswith(".pdf to Downloads"), f"the foot says where the {name} print went, got {foot!r}")
check(len({said("first"), said("second"), said("third")}) == 3, "each print is under a name of its own in the foot")
menu = {i.get("key"): i for i in facts("p1-menu").get("items") or []}
check(menu.get("print", {}).get("name") == "Print" and menu.get("print", {}).get("keys") == "Ctrl P" and not menu.get("print", {}).get("off"),
      f"the page's menu offers Print with its key, got {menu.get('print')}")
# The files themselves (the last run's folder holds three of them, from a folder that was not there).
fresh = work / "fresh" / "Downloads"
files = {p.name: p.read_bytes() for p in fresh.iterdir()} if fresh.is_dir() else {}
check(len(files) == 3, f"with no Downloads folder the print makes it and three files are written, got {sorted(files)}")
for n, data in files.items():
    sheets = len(re.findall(rb"/Type\s*/Page[^s]", data))
    check(data.startswith(b"%PDF-") and sheets > 1, f"{n} is a PDF of the whole page (more than one sheet), got {data[:8]!r} with {sheets} sheets")
blank = {i.get("key"): i.get("off") for i in facts("blank-menu").get("items") or []}
check(blank.get("print") is True, f"a Browser with no page offers Print switched off, got {blank}")
check(said('blank', '') == '', f"and Ctrl+P there says nothing, got {said('blank', '')!r}")
check((work / "after-blank.txt").read_text() == (work / "after-page.txt").read_text(), "and prints nothing (the folder holds what it did before)")
for log_name in ("app-page.log", "app-blank.log", "app-fresh.log"):
    log = [x for x in (work / log_name).read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
    check(not log, f"the app printed messages ({log_name}): " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: Ctrl+P and the menu print the page to a PDF in Downloads under a new name each time and the foot says so")
PYEOF
