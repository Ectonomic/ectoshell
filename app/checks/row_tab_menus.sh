#!/usr/bin/env bash
# Check: the secondary button on a shell's row in the rail and on a tab of the column opens the window's own menu. Real
# pointer events go through the window (which is never shown). A second shell is started and a command runs in the
# first. It fails unless: a row's menu offers "Close shell" (with Ctrl Shift W on the row of the shell showing, and the
# program named where one runs in the shell), a press on it closes that shell and no other and ends the program; a
# tab's menu offers "Close" and "Close other panels"; "Close other panels" leaves that tab alone and is switched off
# when there is no other; and "Close" closes the tab. Uses no Claude Code; the person's settings are not touched. Needs the
# release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
cleanup() {
  # The one command the check starts (`sleep 317`), if it is still there.
  for pid in $(pgrep -u "$(id -u)" -x sleep || true); do
    [ "$(tr '\0' ' ' < /proc/$pid/cmdline 2>/dev/null)" = "sleep 317 " ] && kill "$pid" 2>/dev/null || true
  done
  rm -rf "$work"
}
trap cleanup EXIT
sed "s|OUT|$work|g" "$here/row_tab_menus/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND"' ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/run.log" 2>&1) || true
alive=no
for pid in $(pgrep -u "$(id -u)" -x sleep || true); do
  [ "$(tr '\0' ' ' < /proc/$pid/cmdline 2>/dev/null)" = "sleep 317 " ] && alive=yes
done
python3 -I - "$work" "$alive" <<'PYEOF'
import json, sys, pathlib
work, alive = pathlib.Path(sys.argv[1]), sys.argv[2] == "yes"
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
idle, busy = facts("idle-row"), facts("busy-row")
check(idle.get("open") is True and [(i["key"], i["name"], i["keys"]) for i in idle.get("items", [])] == [("close", "Close shell", "")],
      f"the menu of a row that is not showing offers only Close shell, got {idle.get('open')} {idle.get('items')}")
check(idle.get("popup") is True, "it is the app's own pop-up menu")
check(facts("pressed-away").get("open") is False, "a press on another place while the menu is open only closes it, as beside any menu")
check(busy.get("open") is True and [(i["key"], i["name"], i["keys"]) for i in busy.get("items", [])] == [("close", "Close shell and end sleep", "Ctrl Shift W")],
      f"the showing shell's row says its shortcut, and with a program running names the program it ends, got {busy.get('items')}")
a = facts("after-close")
check(a.get("rows") == 1 and a.get("sessions") and a["sessions"][0].get("id") == "2", f"choosing it closes that shell and no other, got {a.get('rows')} rows {[s.get('id') for s in a.get('sessions', [])]}")
check(not alive, "the program that ran in the closed shell is gone")
check(facts("after-close-menu").get("open") is False, "the menu closes once it is chosen")
before = facts("tabs-before").get("panels") or []
check(len(before) >= 3, f"three panels are open, got {before}")
m = facts("tab-menu")
check([i["name"] for i in m.get("items", [])] == ["Close", "Close other panels"] and not any(i["off"] for i in m.get("items", [])), f"a tab's menu offers Close and Close other panels, got {m.get('items')}")
o = facts("tabs-others")
check(o.get("panels") == ["chart"] and o.get("panel") == "chart", f"Close other panels closes every other tab and leaves this one, got {o.get('panels')} showing {o.get('panel')}")
n = facts("tab-menu-alone")
check([(i["name"], i["off"]) for i in n.get("items", [])] == [("Close", False), ("Close other panels", True)], f"with no other panel Close other panels is switched off, got {n.get('items')}")
c = facts("tabs-closed")
check(c.get("panels") == [], f"Close closes the tab, got {c.get('panels')}")
log = [l for l in (work / "run.log").read_text().splitlines() if l.strip() and not any(x in l for x in ("DevTools listening", "GBM is not supported", "mime.cache"))]
check(not log, "the run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the secondary button on a shell's row and on a tab opens the window's menu: Close shell (naming the program it ends), and Close and Close other panels")
PYEOF
