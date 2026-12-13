#!/usr/bin/env bash
# Check: Print sends a page to a printer through the desktop's print service. The service here is a stand-in on a
# message bus of the check's own (page_print_dialog/portal.py): no dialog is shown, nothing reaches a real printer, and
# the person's own bus is never asked. A page of 180 lines served from this machine is printed with Ctrl+P (the real
# key through the window, which is not shown). It fails unless
#  - the service is asked for its dialog with the page's title, and is then handed a PDF of the whole page (more than
#    one sheet) laid out for the paper the dialog chose (US Letter on its side), with the dialog's token; the foot says
#    "Sent <title> to the printer"; nothing is written into Downloads and the app's own copy of the PDF is deleted;
#  - the menu offers "Print" with its key and "Save as PDF", and "Save as PDF" writes into Downloads without the service;
#  - a dialog the person closes prints nothing and says nothing;
#  - a file chosen in the dialog is named in the foot ("Saved Out.pdf to Kept pages");
#  - a print the service refuses says "Could not print <title>";
#  - on a bus with no print service at all, Ctrl+P saves a PDF into Downloads as "Save as PDF" does.
# What a real desktop's dialog and a real printer do with the PDF is not checked here. Needs the
# release build, python3 with its dbus and gi modules, and dbus-run-session. PANEL_MODE=window runs it with the page in
# the window's own scene.
set -euo pipefail
if [ -z "${ECTO_PRINT_CHECK_BUS:-}" ]; then
  command -v dbus-run-session > /dev/null || { echo "needs dbus-run-session"; exit 2; }
  python3 -I -c "import dbus, gi" 2>/dev/null || { echo "needs python3's dbus and gi modules"; exit 2; }
  # The check's own bus can start no service by itself (its settings name no folder of services): a bus made the usual
  # way would start the desktop's real print service when the app asks for it by name, with its real dialog.
  bus_rules=$(mktemp "${TMPDIR:-/tmp}/ectoshell-check-bus.XXXXXX")
  printf '%s\n' '<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">' \
    '<busconfig><type>session</type><listen>unix:tmpdir=/tmp</listen>' \
    '<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>' > "$bus_rules"
  status=0
  ECTO_PRINT_CHECK_BUS=1 dbus-run-session --config-file="$bus_rules" -- bash "$0" "$@" || status=$?
  rm -f "$bus_rules"
  exit $status
fi
source "$(dirname "$0")/page_run.inc"
mkdir -p "$work/served" "$work/home/Downloads" "$work/portal"
cp "$here/page_print_dialog/page.html" "$work/served/page.html"
serve "$work/served"
# (The app is told to ask the desktop's usual service by name: a run driven by a script asks none unless it is.)
page_env="ECTOSHELL_PRINT_SERVICE=org.freedesktop.portal.Desktop XDG_CACHE_HOME=$work/home/.cache"
# First with no print service on the bus.
page_run "$here/page_print_dialog/once.json" "http://127.0.0.1:$port/page.html"
cp "$work/app.log" "$work/app-none.log"; cp "$work/once.json" "$work/none.json"
ls "$work/home/Downloads" > "$work/after-none.txt"; rm -f "$work/home/Downloads"/*
python3 -I "$here/page_print_dialog/portal.py" "$work/portal" > "$work/portal.log" 2>&1 &
portal=$!
trap 'kill "$portal" 2>/dev/null || true; cleanup' EXIT
for _ in $(seq 50); do [ -e "$work/portal/ready" ] && break; sleep 0.1; done
[ -e "$work/portal/ready" ] || { echo "FAILED: the stand-in print service did not start:"; cat "$work/portal.log"; exit 1; }
echo print > "$work/portal/mode"
page_run "$here/page_print_dialog/print.json" "http://127.0.0.1:$port/page.html"
cp "$work/app.log" "$work/app-print.log"
ls "$work/home/Downloads" > "$work/after-print.txt"
find "$work/home/.cache" -name '*.pdf' > "$work/left.txt" 2>/dev/null || true
for mode in cancel file refuse; do
  echo "$mode" > "$work/portal/mode"
  page_run "$here/page_print_dialog/once.json" "http://127.0.0.1:$port/page.html"
  cp "$work/app.log" "$work/app-$mode.log"; cp "$work/once.json" "$work/$mode.json"
done
ls "$work/home/Downloads" > "$work/after-all.txt"
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib, re
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def foot(name): return (facts(name).get("claude") or {}).get("foot", "")
title = "Print me / 100%"
name = "Print me 100%"
none = (work / "after-none.txt").read_text().split("\n")[:-1]
check(none == [name + ".pdf"] and foot("none") == f"Saved {name}.pdf to Downloads", f"with no print service Ctrl+P saves a PDF into Downloads and says so, got {none} and {foot('none')!r}")
try: calls = json.loads((work / "portal" / "calls.json").read_text())
except Exception as e: calls = []; failures.append(f"the stand-in service was never called ({e})")
by_mode = {}
mode = None
for c in calls:
    if c["call"] == "PreparePrint": mode = c["mode"]
    by_mode.setdefault(mode, []).append(c)
p = by_mode.get("print", [])
check([c["call"] for c in p] == ["PreparePrint", "Print"], f"Ctrl+P asks for the dialog once and then prints once, got {[c['call'] for c in p]}")
check(all(c["title"] == title for c in p), f"both calls carry the page's title, got {[c['title'] for c in p]}")
sent = next((c for c in p if c["call"] == "Print"), None)
if sent:
    check(sent["token"] == 77, f"the print carries the dialog's token, got {sent['token']}")
    data = (work / "portal" / sent["file"]).read_bytes()
    sheets = len(re.findall(rb"/Type\s*/Page[^s]", data))
    check(data.startswith(b"%PDF-") and sheets > 1, f"the service is handed a PDF of the whole page (more than one sheet), got {data[:8]!r} with {sheets} sheets")
    boxes = {tuple(round(float(n)) for n in m.split()) for m in re.findall(rb"/MediaBox\s*\[\s*([\d. ]+?)\s*\]", data)}
    check(boxes == {(0, 0, 792, 612)}, f"every sheet is US Letter on its side (792 by 612 points), got {sorted(boxes)}")
check(foot("print") == f"Sent {title} to the printer", f"the foot says the page was sent, got {foot('print')!r}")
after_print = (work / "after-print.txt").read_text().split("\n")[:-1]
check(after_print == [name + ".pdf"], f"the print writes nothing into Downloads and Save as PDF writes one file there, got {after_print}")
check(foot("pdf") == f"Saved {name}.pdf to Downloads", f"Save as PDF says where the file went, got {foot('pdf')!r}")
check((work / "left.txt").read_text().strip() == "", f"the app's own copy of the PDF is deleted, left: {(work / 'left.txt').read_text().strip()}")
menu = {i.get("key"): i for i in facts("menu").get("items") or []}
check(menu.get("print", {}).get("name") == "Print" and menu.get("print", {}).get("keys") == "Ctrl P" and not menu.get("print", {}).get("off"), f"the page's menu offers Print with its key, got {menu.get('print')}")
check(menu.get("pdf", {}).get("name") == "Save as PDF" and not menu.get("pdf", {}).get("off"), f"and Save as PDF, got {menu.get('pdf')}")
check([c["call"] for c in by_mode.get("cancel", [])] == ["PreparePrint"] and foot("cancel") == "", f"a dialog that is closed prints nothing and says nothing, got {[c['call'] for c in by_mode.get('cancel', [])]} and {foot('cancel')!r}")
check([c["call"] for c in by_mode.get("file", [])] == ["PreparePrint", "Print"] and foot("file") == "Saved Out.pdf to Kept pages", f"a file chosen in the dialog is named in the foot, got {foot('file')!r}")
check(foot("refuse") == f"Could not print {title}", f"a print the service refuses is said to have failed, got {foot('refuse')!r}")
check((work / "after-all.txt").read_text() == (work / "after-print.txt").read_text(), "none of those writes into Downloads")
for log_name in ("app-none.log", "app-print.log", "app-cancel.log", "app-file.log", "app-refuse.log"):
    log = [x for x in (work / log_name).read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
    check(not log, f"the app printed messages ({log_name}): " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: Ctrl+P shows the desktop's print dialog, hands the print service a PDF for the paper chosen there and says where the page went; with no service the page is saved as a PDF")
PYEOF
