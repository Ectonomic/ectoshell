#!/usr/bin/env bash
# Check: a download link on the Browser page saves the file. A page from this machine has a link that downloads a
# file and one that downloads a file that is not there; the real pointer presses them through the window, which is
# not shown. It fails unless the file is saved into the Downloads folder of the check's own home folder (the
# desktop's place for it), a file already there under that name is left as it was and the new one gets another name,
# a second download of the same file gets a third, the panel's foot says "Saved <name> to Downloads" each time, and a
# file that is not there says in plain words that it could not be saved. The person's own Downloads folder is never
# used. Needs the release build and python3. PANEL_MODE=window runs it with the page in the window's own scene.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
mkdir -p "$work/served" "$work/home/Downloads"
cp "$here/page_download/page.html" "$work/served/page.html"
printf 'The report, from the page.\n' > "$work/served/report.txt"
printf 'Mine, already here.\n' > "$work/home/Downloads/report.txt"
serve "$work/served"
page_run "$here/page_download/steps.json" "http://127.0.0.1:$port/page.html"
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def said(name): return (facts(name).get("claude") or {}).get("foot", "")
folder = work / "home" / "Downloads"
files = {p.name: p.read_text() for p in folder.iterdir()} if folder.is_dir() else {}
check(files.get("report.txt") == "Mine, already here.\n", f"a file already in Downloads is left as it was, got {files.get('report.txt')!r}")
saved = sorted(n for n in files if n != "report.txt")
check(len(saved) == 2 and all(files[n] == "The report, from the page.\n" for n in saved), f"each download is saved under a name of its own with the page's file in it, got {saved}")
first, second = said("first"), said("second")
check(first.startswith("Saved report") and first.endswith(" to Downloads") and any(n in first for n in saved), f"the foot says where the first went, got {first!r}")
check(second.startswith("Saved report") and second.endswith(" to Downloads") and second != first, f"and the second, under its own name, got {second!r}")
gone = said("missing")
check(gone.startswith("Could not save nothing") and not gone.endswith(": "), f"a file that is not there says in plain words that it could not be saved, got {gone!r}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a download link saves the file into Downloads under a new name and the foot says so")
PYEOF
