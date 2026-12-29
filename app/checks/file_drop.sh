#!/usr/bin/env bash
# Check: files dragged onto a shell from another program, by a real drag on a desktop of the check's own (kwin_wayland --virtual,
# in a session bus of its own, so nothing appears on the person's desktop). A stand-in for a file manager (file_drop/source.qml)
# offers the files as text/uri-list, with percent escapes, offering a move as Dolphin does, and drag.py moves and presses KWin's
# own pointer (through KWin's EIS interface). Four drops:
#   - onto the terminal's rows with the stand-in for Claude Code (prompt_box/claude) in front, a picture and two PDFs, one with a
#     space in its name: the picture is attached to the words (and reaches Claude Code as a pasted picture does), and each PDF is
#     named after the words with Claude Code's at sign ("@/a/doc.pdf", "@\"/a/my doc.pdf\"");
#   - onto the writing box at a shell's prompt, a name with a space, one with a quote and double quotes, and a picture: each is
#     named in single quotes, and the shell reads each as one word;
#   - words, not files: they go in as a paste of them;
#   - onto the terminal with a program on the whole screen (file_drop/full_screen): the names are pasted as Konsole pastes
#     them, each in quotes only where the shell needs them, with a space after each.
# It fails unless each drop puts in just that; each was taken, and the file manager was told it was a copy (KWin reported a copy
# even with a move asked for, so the app's asking for a copy is not proven here);
# while a file is held over the shell the place it would go is ringed (the writing box, or the terminal's rows when the
# program has the whole screen); and the app printed nothing. "not run" where kwin_wayland, dbus-run-session, Qt's qml program,
# libei or python's dbus module is missing. Needs the release build and python3. Set KEEP=<folder> to keep what the check saw.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
qml=$(command -v qml6 || command -v qml || ls /usr/lib64/qt6/bin/qml /usr/lib/qt6/bin/qml /usr/lib/x86_64-linux-gnu/qt6/bin/qml 2>/dev/null | head -1 || true)
if ! command -v kwin_wayland > /dev/null || ! command -v dbus-run-session > /dev/null || [ -z "$qml" ] \
   || ! python3 -I -c 'import ctypes, dbus; ctypes.CDLL("libei.so.1")' 2> /dev/null; then
  echo "ok: not run (kwin_wayland, dbus-run-session, Qt's qml program, libei and python's dbus module are needed for a real drag)"; exit 0
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
cleanup() {
  for pid in $(pgrep -u "$(id -u)" -f "$here/prompt_box/claude $work" || true) $(pgrep -u "$(id -u)" -f "$here/file_drop/full_screen $work" || true); do
    kill "$pid" 2>/dev/null || true
  done
  [ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.json "$work"/*.txt "$work"/*.log "$work"/*.bin "$work"/*.png "$KEEP"/ 2>/dev/null; } || true
  rm -rf "$work"
}
trap cleanup EXIT
mkdir -p "$work/home" "$work/drop" "$work/kwin-config"
# The files to drag: two pictures Claude Code takes (real PNGs), two PDFs, and names a shell must be careful with.
python3 -I - "$work/drop" <<'PYEOF'
import pathlib, struct, sys, zlib
folder = pathlib.Path(sys.argv[1])
def chunk(kind, data): return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 8, 8, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(b"".join(b"\0" + b"\x80\xc0\x40" * 8 for _ in range(8)))) + chunk(b"IEND", b"")
for name in ("pic one.png", "plain.png"): (folder / name).write_bytes(png)
for name in ("doc.pdf", "my doc.pdf"): (folder / name).write_bytes(b"%PDF-1.4\n%%EOF\n")
for name in ("name with space.txt", "it's \"q\".txt"): (folder / name).write_text("words\n")
PYEOF
d=$work/drop
python3 -I - "$work" "$d" <<'PYEOF'
import json, sys
work, d = sys.argv[1], sys.argv[2]
json.dump([
    {"name": "claude", "offer": ["uris", [f"{d}/pic one.png", f"{d}/doc.pdf", f"{d}/my doc.pdf"]], "onto": "terminal"},
    {"name": "shell", "offer": ["uris", [f"{d}/name with space.txt", f"{d}/it's \"q\".txt", f"{d}/plain.png"]], "onto": "box"},
    {"name": "words", "offer": ["text", "words dropped here"], "onto": "box"},
    {"name": "full", "offer": ["uris", [f"{d}/name with space.txt", f"{d}/plain.png"]], "onto": "terminal"},
], open(f"{work}/rounds.json", "w"))
PYEOF
sed "s|STANDIN|$here/prompt_box/claude|g; s|FULL|$here/file_drop/full_screen|g; s|OUT|$work|g" "$here/file_drop/steps.json" > "$work/steps.json"
socket="ectoshell-check-$$"
cat > "$work/run.sh" <<RUN
XDG_CONFIG_HOME="$work/kwin-config" KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 kwin_wayland --virtual --width 2560 --height 1440 --socket $socket --no-lockscreen > "$work/kwin.log" 2>&1 &
compositor=\$!
python3 -I -c 'import os, sys, time
path = os.path.join(os.environ["XDG_RUNTIME_DIR"], sys.argv[1])
for _ in range(100):
    if os.path.exists(path): break
    time.sleep(0.1)
time.sleep(1)' $socket
export WAYLAND_DISPLAY=$socket QT_QPA_PLATFORM=wayland DISPLAY= QT_FORCE_STDERR_LOGGING=1
(cd "$work" && HOME="$work/home" HISTFILE= ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini" \
   ECTO_SCRIPT="$work/steps.json" timeout 180 "$app" > "$work/app.log" 2>&1) &
shown=\$!
timeout 170 python3 -I "$here/file_drop/drag.py" "$work" "$qml" "$here/file_drop/source.qml" > "$work/drag.log" 2>&1 || true
wait \$shown || true
kill \$compositor; wait \$compositor 2>/dev/null || true  # (KWin writes its settings as it ends: the folder goes after.)
RUN
dbus-run-session -- bash "$work/run.sh" > "$work/session.log" 2>&1 || true
python3 -I - "$work" "$d" <<'PYEOF'
import json, pathlib, sys
work, d = pathlib.Path(sys.argv[1]), sys.argv[2]
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def near(ring, around, grow):
    return ring is not None and all(abs(a - b) <= 1 for a, b in zip(ring, [around[0] - grow, around[1] - grow, around[2] + 2 * grow, around[3] + 2 * grow]))
drag = facts("drag")
if not drag:
    failures.append("the drags did not all run: " + " | ".join((work / "drag.log").read_text().splitlines()[-3:]) if (work / "drag.log").exists() else "drag.py did not run")
for name, took in drag.items():
    check(took.get("took") == ["1"], f"the {name} drop is taken, and the file manager is told it was a copy, got {took.get('took')}")
check(all(p.exists() for p in pathlib.Path(d).iterdir()) and len(list(pathlib.Path(d).iterdir())) == 6, "every file dragged is still where it was")

# Claude Code in front: dropped on the terminal's rows, the files go to the writing box.
h, a = facts("hover-claude"), facts("after-claude")
check(h.get("into") == "box" and h.get("over") is True and near(h.get("ring"), h.get("box", [0] * 4), 2),
      f"while files are held over the terminal with Claude Code in front, the writing box is ringed, got into {h.get('into')} over {h.get('over')} ring {h.get('ring')} box {h.get('box')}")
check(a.get("pictures") == [f"{d}/pic one.png"], f"the picture is attached to the words, got {a.get('pictures')}")
check(a.get("text") == f'look at @{d}/doc.pdf @"{d}/my doc.pdf" ', f"each PDF is named with Claude Code's at sign after the words, got {a.get('text')!r}")
heard = (work / "heard.txt").read_text().splitlines() if (work / "heard.txt").exists() else []
check(f"PICTURE {d}/pic one.png" in heard, f"the picture reaches Claude Code as a pasted one does, got {heard}")
check(any(f'look at @{d}/doc.pdf @"{d}/my doc.pdf"' in line for line in heard), f"the words with the PDFs' names reach Claude Code, got {heard}")

# A shell's prompt: each name in quotes, and the shell reads each as one word.
h, a = facts("hover-shell"), facts("after-shell")
check(h.get("into") == "box" and h.get("over") is True and near(h.get("ring"), h.get("box", [0] * 4), 2),
      f"while files are held over the writing box at a shell, the box is ringed, got into {h.get('into')} over {h.get('over')} ring {h.get('ring')}")
quoted = f"printf '<%s>\\n' '{d}/name with space.txt' '{d}/it'\\''s \"q\".txt' '{d}/plain.png' "
check(a.get("text") == quoted, f"at a shell each file is named in single quotes, got {a.get('text')!r}")
check(a.get("pictures") == [], f"at a shell a picture is named, not attached, got {a.get('pictures')}")
screen = (work / "shell.txt").read_text() if (work / "shell.txt").exists() else ""
for name in ("name with space.txt", "it's \"q\".txt", "plain.png"):
    check(f"<{d}/{name}>" in screen, f"the shell reads {name!r} as one word, got {screen.strip().splitlines()[-4:]}")

# Words, not files.
a = facts("after-words")
check(a.get("text") == "echo words dropped here", f"words dropped go in as a paste of them, got {a.get('text')!r}")

# A program on the whole screen: pasted as Konsole pastes them.
h = facts("hover-full")
area = h.get("area", [0] * 4)
ring = h.get("ring")
check(h.get("into") == "terminal" and h.get("over") is True and ring is not None and ring[0] > area[0] and ring[1] > area[1]
      and ring[0] + ring[2] < area[0] + area[2] and ring[1] + ring[3] < area[1] + area[3],
      f"while files are held over a program on the whole screen, the terminal's rows are ringed, got into {h.get('into')} over {h.get('over')} ring {ring} in {area}")
given = (work / "given.bin").read_bytes() if (work / "given.bin").exists() else b""
want = f"\x1b[200~'{d}/name with space.txt' {d}/plain.png \x1b[201~".encode()
check(given == want, f"a program on the whole screen is given the names as Konsole pastes them, got {given!r}")

log = [x for x in (work / "app.log").read_text().splitlines() if x.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: files dragged from another program are attached (pictures) or named with Claude Code's at sign, named in quotes at a shell, pasted as Konsole pastes them into a program on the whole screen, words go in as a paste, every drop is taken, and the place a drop would go is ringed")
PYEOF
