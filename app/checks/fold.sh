#!/usr/bin/env bash
# Check: the Shells rail furls and unfurls with an animation, and not for a person whose desktop asks for less
# motion. The rail's place is noted at every move from the moment the title bar's button is pressed (the button's own
# action, TestDriver.qml's foldRail). With the default settings the rail must pass through places between open and
# folded, the terminal's column must grow into the room it leaves, and the fold must take a short time; the same
# backwards. With KDE's "Animation speed" at instant (AnimationDurationFactor=0 in kdeglobals, in a config folder of
# the check's own, never the person's) every note must be an end place. Shows no window. Needs the release build and
# python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/normal" "$work/instant" "$work/config"
printf '[KDE]\nAnimationDurationFactor=0\n' > "$work/config/kdeglobals"
for mode in normal instant; do
  sed "s|OUT|$work/$mode|g" "$here/fold/steps.json" > "$work/$mode.steps.json"
done
run() { (cd "$work" && QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/$1.steps.json" XDG_CONFIG_HOME="$2" timeout 60 "$app" > "$work/$1.log" 2>&1) || true; }
run normal "$work/none"
run instant "$work/config"
python3 -I - "$work" <<'PY'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(mode, name):
    try: return json.loads((work / mode / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{mode}/{name}: nothing was written ({e})"); return {"noted": [], "now": {}}
W = 248
for mode in ("normal", "instant"):
    for way, name in (("folding", "close"), ("unfolding", "open")):
        f = facts(mode, name)
        notes, now = f["noted"], f["now"]
        folding = way == "folding"
        end = -W if folding else 0
        middle = [n for n in notes if -W < n["railX"] < 0]
        check(now.get("railX") == end and now.get("railVisible") is (not folding), f"{mode}: the rail must end {'folded' if folding else 'open'}, got {now}")
        check(now.get("mainX") == (0 if folding else W + 1) and now.get("mainWidth", 0) > 0, f"{mode}: the main column must end at the rail's edge, got {now}")
        if mode == "normal":
            check(len(middle) >= 2, f"{way}: the rail must pass through places between open and folded, got {[n['railX'] for n in notes]}")
            order = [n["railX"] for n in notes]
            check(order == sorted(order, reverse=folding), f"{way}: the rail must move one way only, got {order}")
            last = notes[-1]["t"] if notes else 0
            check(100 <= last <= 600, f"{way}: the fold must take a short time (about 180 ms), took {last} ms")
            widths = [n["mainWidth"] for n in notes]
            check(widths == sorted(widths, reverse=not folding) and len(set(widths)) > 2, f"{way}: the terminal's column must grow into the room, step by step, got {widths}")
            # An ease out: more than half the distance is covered in the first half of the time.
            half = [n for n in notes if n["t"] <= last / 2]
            if half and last:
                covered = abs(half[-1]["railX"] - notes[0]["railX"]) / W
                check(covered > 0.5, f"{way}: the fold must ease out (over half the way in the first half of the time), covered {covered:.2f}")
        else:
            check(not middle, f"{mode} (animation speed at instant): the rail must go straight to its end, got {[n['railX'] for n in notes]}")
for mode in ("normal", "instant"):
    log = [l for l in (work / f"{mode}.log").read_text().splitlines() if l.strip()]
    check(not log, f"the {mode} run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the rail furls and unfurls in about 180 ms with an ease out, the terminal's column growing into the room, and goes straight to its place when the desktop's animation speed is at instant")
PY
