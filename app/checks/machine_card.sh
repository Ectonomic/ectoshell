#!/usr/bin/env bash
# Check: the machine's hover card. With the pointer resting on the readings at the rail's foot, a card beside them
# says what the percentages are of: the processor by name, its share of this machine's own count of threads, and
# memory as an amount of this machine's own total; on a machine with a graphics card, the card's share and its
# memory as an amount too. It is not there before the pointer rests, stays inside the window, and goes when the
# pointer leaves. The numbers are this machine's own, read as the check runs, so the check compares them with
# what the kernel says. Shows no window. Needs the release build and python3. Set KEEP=<folder> to keep the picture.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/machine_card/steps.json" > "$work/steps.json"
(cd "$work" && ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 60 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, os, re, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
check(facts("before").get("shown") is False, "the card is not there before the pointer rests on the readings")
s = facts("shown")
rows = dict(s.get("rows") or [])
threads = os.cpu_count()
total = next(int(line.split()[1]) for line in open("/proc/meminfo") if line.startswith("MemTotal:")) / 1048576
check(s.get("shown") is True and s.get("parts", "") != "", f"with the pointer resting there the card shows, naming the machine's parts, got shown {s.get('shown')} parts {s.get('parts')!r}")
check(re.fullmatch(rf"\d+% of {threads} threads?", rows.get("CPU", "")) is not None, f"the processor's share is of this machine's {threads} threads, got {rows.get('CPU')!r}")
ram = re.fullmatch(r"(\d+\.\d) of (\d+\.\d) GB", rows.get("RAM", ""))
check(ram is not None and abs(float(ram.group(2)) - total) < 0.06 and 0 < float(ram.group(1)) < float(ram.group(2)), f"memory is an amount of this machine's {total:.1f} GB, got {rows.get('RAM')!r}")
if "GPU" in rows:
    check(re.fullmatch(r"\d+%(, at \d+°C)?", rows["GPU"]) is not None and re.fullmatch(r"\d+\.\d of \d+\.\d GB", rows.get("VRAM", "")) is not None,
          f"a machine with a graphics card says its share and its memory as an amount, got {rows.get('GPU')!r} {rows.get('VRAM')!r}")
w, h = (s.get("window") or [0, 0])
check(s.get("x", -1) >= 248 and s.get("x", 0) + s.get("width", 1e9) <= w and s.get("y", -1) >= 0 and s.get("y", 0) + s.get("height", 1e9) <= h, f"the card stands beside the rail, inside the window, got {s.get('x')},{s.get('y')} {s.get('width')}x{s.get('height')} in {w}x{h}")
check(facts("gone").get("shown") is False, "it goes when the pointer leaves")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: resting on the machine's readings shows a card with what they are of (" + ", ".join(f"{k} {v}" for k, v in rows.items() if k != "Held by") + "), and it goes with the pointer")
PYEOF
