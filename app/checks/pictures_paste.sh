#!/usr/bin/env bash
# Check: a picture pasted into the writing box. With Claude Code in front (a stand-in named "claude" that takes a
# pasted picture file as Claude Code 2.1.326 was seen to on November 17, 2026: a paste that is the file's path and
# nothing else becomes "[Image #1]") a copied picture is saved as a file and attached to the words, copied picture
# files are attached as they are, one can be taken off again, and Send hands Claude Code every picture and then the
# words. At a shell's prompt a pasted picture's file is named in the command. The pictures are handed to the app as
# if they had been copied; the person's clipboard is not read or changed. Shows no window and uses no Claude Code.
# Needs the release build, bash and python3. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
cleanup() {
  for pid in $(pgrep -u "$(id -u)" -f "$here/prompt_box/claude $work" || true); do kill "$pid" 2>/dev/null || true; done
  [ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT
sed "s|STANDIN|$here/prompt_box/claude|g; s|OUT|$work|g" "$here/pictures_paste/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder" "$work/src" "$work/pasted"
# Three pictures and a file that is not one: two colors side by side, so a saved copy can be told from a blank.
python3 -I - "$work/src" <<'PYEOF'
import struct, sys, zlib, pathlib
src = pathlib.Path(sys.argv[1])
def png(path, w, h, left, right):
    rows = b"".join(b"\x00" + bytes(left) * (w // 2) + bytes(right) * (w - w // 2) for _ in range(h))
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))
png(src / "shot.png", 64, 40, (57, 135, 229), (217, 89, 38))
png(src / "chart.png", 48, 48, (25, 158, 112), (201, 133, 0))
# A picture of another kind, by its own name: the app goes by what the file is as well as what it is called.
png(src / "photo with a space.jpg", 32, 32, (213, 81, 129), (57, 135, 229))
(src / "notes.txt").write_text("not a picture\n")
PYEOF
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_PASTED_DIR="$work/pasted" ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, struct, sys, zlib, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def pixels(path):
    d = path.read_bytes(); at = 8; chunks = []
    while at < len(d):
        n, kind = struct.unpack(">I4s", d[at:at+8]); chunks.append((kind, d[at+8:at+8+n])); at += 12 + n
    w, h, depth, color = struct.unpack(">IIBB", chunks[0][1][:10])
    bpp = {2: 3, 6: 4}[color]
    raw = zlib.decompress(b"".join(c for k, c in chunks if k == b"IDAT"))
    rows, prev, stride = [], bytearray(w * bpp), w * bpp
    for y in range(h):
        f = raw[y * (stride + 1)]; line = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0; b = prev[i]; c = prev[i - bpp] if i >= bpp else 0
            if f == 1: line[i] = (line[i] + a) & 255
            elif f == 2: line[i] = (line[i] + b) & 255
            elif f == 3: line[i] = (line[i] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c; pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(line); prev = line
    return w, h, (lambda x, y: tuple(rows[y][x * bpp:x * bpp + 3]))
src = work / "src"
shell = facts("shell")
check(shell.get("pictures") == [] and shell.get("text") == f"'{src}/chart.png' ", f"at a shell's prompt a pasted picture's file is named in the command, in quotes, got {shell.get('text')!r} with {shell.get('pictures')} attached")
empty = facts("empty")
check(empty.get("pictures") == [] and empty.get("canSend") is False, f"with Claude Code in front the box starts with nothing attached and nothing to send, got {empty.get('pictures')} {empty.get('canSend')}")
one = facts("one")
saved = [pathlib.Path(p) for p in one.get("pictures") or []]
check(len(saved) == 1 and saved[0].parent == work / "pasted" and saved[0].name.startswith("pasted-") and saved[0].suffix == ".png",
      f"a copied picture is saved as a PNG in the app's own folder and attached, got {one.get('pictures')}")
if len(saved) == 1 and saved[0].exists():
    w, h, at = pixels(saved[0])
    check((w, h) == (64, 40) and at(5, 5) == (57, 135, 229) and at(60, 30) == (217, 89, 38), f"the saved file is the picture that was copied, got {w}x{h} with {at(5, 5)} and {at(60, 30)}")
else:
    check(False, "the saved picture is not on disk")
check(one.get("canSend") is True and one.get("text") == "" and one.get("boxHeight", 0) > empty.get("boxHeight", 0) + 30, f"a picture alone can be sent, and the box grows to show it, got canSend {one.get('canSend')} height {one.get('boxHeight')} from {empty.get('boxHeight')}")
three = facts("three").get("pictures") or []
check(len(three) == 3 and three[1:] == [f"{src}/chart.png", f"{src}/photo with a space.jpg"], f"copied picture files are attached as they are, each once, and a file that is no picture is not, got {three}")
two = facts("two").get("pictures") or []
check(len(two) == 2 and two[1] == f"{src}/photo with a space.jpg" and two[0] == three[0] if three else False, f"one taken off leaves the others, got {two}")
heard = (work / "heard.txt").read_text().splitlines() if (work / "heard.txt").exists() else []
check(heard[:3] == [f"PICTURE {two[0] if two else '?'}", f"PICTURE {src}/photo with a space.jpg", "[Image #1][Image #2] what changed between these two?"],
      f"Send hands Claude Code each picture and then the words, got {heard[:3]}")
sent = facts("sent")
check(sent.get("pictures") == [] and sent.get("text") == "" and sent.get("canSend") is False, f"once sent the box is empty again, got {sent.get('pictures')} {sent.get('text')!r}")
check(len(heard) >= 5 and heard[3].startswith(f"PICTURE {work}/pasted/pasted-") and heard[4] == "[Image #3]", f"a picture with no words is sent by itself, got {heard[3:5]}")
check(heard[5:] == ["and words alone"], f"words with no picture go as they always did, got {heard[5:]}")
log = [l for l in (work / "app.log").read_text().splitlines() if l.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a picture pasted into the box is saved and attached, picture files are attached as they are, one can be taken off, Send hands Claude Code every picture and then the words, a picture goes by itself, and at a shell's prompt the file is named in the command")
PYEOF
