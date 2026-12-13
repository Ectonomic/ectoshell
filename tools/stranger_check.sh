#!/usr/bin/env bash
# The stranger check: install and run a staged Ectoshell the way a person who is not its author would. It copies the
# staged folder somewhere else (so nothing of the source tree can be reached), installs it from there into an empty
# home folder with the install script's own defaults, and checks the menu entry (with desktop-file-validate when
# that program is on this machine), that its name is the one the app gives the desktop, that the icons are the
# mark's files whole, and that the entry's Exec line starts the installed program. Then it runs that program with none
# of the author's settings and a PATH that holds only the system's own programs (so no Claude Code and no Playwright
# MCP server), with no window shown: it must start, run a command in its terminal, say plainly that Claude Code is
# not installed, and print no complaint. Then it uninstalls and fails if a file the install put down is still there,
# or if the uninstall removed anything the install did not put down. A second install, into a made-up root with
# PREFIX and DESTDIR as a packager sets them, goes the same way (and twice, to check an upgrade over an install).
# Not covered: another user account, a machine without the Qt libraries, and a desktop other than this one.
# usage: tools/stranger_check.sh <staged folder>
set -euo pipefail
stage=$(cd "${1:?the staged folder}" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-stranger.XXXXXX")
trap '[ -n "${KEEP:-}" ] || rm -rf "$work"' EXIT
# The staged folder as a person gets it: a copy somewhere else, with nothing of the source tree beside it.
mkdir -p "$work/home" "$work/somewhere" "$work/unpacked"
cp -a "$stage" "$work/unpacked/ectoshell"
unpacked=$work/unpacked/ectoshell
# What the programs a stranger has are: the system's own, and nothing carried over from the author's session.
stranger() { env -i HOME="$work/home" PATH=/usr/bin:/bin SHELL=/bin/sh LANG=C.UTF-8 TMPDIR="$work" "$@"; }
# Every file and folder under a folder, one per line with its kind, for comparing before and after.
tree() { (cd "$1" && find . -mindepth 1 \( -type d -printf 'D %p\n' -o -printf 'F %p\n' \) | sort); }

# 1. Install into the default place (an empty home folder's ~/.local), the way a person would.
stranger "$unpacked/install.sh" > "$work/install.log" 2>&1 || { cat "$work/install.log"; echo "FAILED: install.sh stopped"; exit 1; }
tree "$work/home" > "$work/after-install.txt"
# 2. Run the program the installed menu entry names, with no window shown.
cat > "$work/steps.json" <<JSON
[{"wait": 2500},
 {"draft": "echo stranger-\$((6*7)); claude --version"}, {"send": true},
 {"waitFor": "stranger-42", "timeout": 8000}, {"wait": 1200},
 {"dump": "$work/screen.txt"}, {"appId": "$work/appid.txt"}, {"claudeState": "$work/claude.json"}, {"runs": "$work/runs.json"},
 {"quit": true}]
JSON
entry=$(find "$work/home/.local/share/applications" -name '*.desktop' 2>/dev/null | head -1)
program=$(sed -n 's/^Exec=//p' "$entry" 2>/dev/null | head -1)
# Only what a session on this desktop needs to reach its display is carried over.
(cd "$work/somewhere" && env -i HOME="$work/home" PATH=/usr/bin:/bin SHELL=/bin/sh LANG=C.UTF-8 \
   XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-}" WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-}" DISPLAY="${DISPLAY:-}" XAUTHORITY="${XAUTHORITY:-}" \
   QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 60 "${program:-/nonexistent}" > "$work/app.log" 2>&1) || true
tree "$work/home" > "$work/after-run.txt"
# What was installed, kept for reading after the uninstall has removed it.
cp -a "$work/home/.local" "$work/installed"
validated=skipped
if command -v desktop-file-validate > /dev/null; then
  desktop-file-validate "$entry" > "$work/validate.log" 2>&1 && validated=passed || validated=failed
else echo "note: desktop-file-validate is not on this machine; the menu entry's syntax was not checked" >&2; fi
# 3. Uninstall with the staged folder's script, as a person would.
stranger "$unpacked/install.sh" --uninstall > "$work/uninstall.log" 2>&1 || { cat "$work/uninstall.log"; echo "FAILED: install.sh --uninstall stopped"; exit 1; }
tree "$work/home" > "$work/after-uninstall.txt"
# 4. Uninstall where nothing is installed must say so and fail, not claim to have removed something.
rc=0; stranger "$unpacked/install.sh" --uninstall > "$work/uninstall-again.log" 2>&1 || rc=$?
echo "$rc" > "$work/uninstall-again.rc"
# 5. A packager's way: PREFIX and DESTDIR, installed twice (an upgrade over an install), then removed.
root=$work/root
stranger "$unpacked/install.sh" PREFIX=/usr DESTDIR="$root" > "$work/destdir-install-1.log" 2>&1 || { cat "$work/destdir-install-1.log"; echo "FAILED: install with PREFIX and DESTDIR stopped"; exit 1; }
stranger "$unpacked/install.sh" PREFIX=/usr DESTDIR="$root" > "$work/destdir-install-2.log" 2>&1 || { cat "$work/destdir-install-2.log"; echo "FAILED: a second install with PREFIX and DESTDIR stopped"; exit 1; }
tree "$root" > "$work/root-after-install.txt"
cp "$(find "$root/usr/share/applications" -name '*.desktop' 2>/dev/null | head -1)" "$work/root-entry.desktop" 2>/dev/null || true
stranger "$unpacked/install.sh" --uninstall PREFIX=/usr DESTDIR="$root" > "$work/destdir-uninstall.log" 2>&1 || { cat "$work/destdir-uninstall.log"; echo "FAILED: uninstall with PREFIX and DESTDIR stopped"; exit 1; }
tree "$root" > "$work/root-after-uninstall.txt"
# 6. Asking for a prefix that is not safe to write into a menu entry must be refused plainly, before anything is written.
mkdir -p "$work/odd prefix"
rc=0; stranger "$unpacked/install.sh" PREFIX="$work/odd prefix" > "$work/odd.log" 2>&1 || rc=$?
echo "$rc" > "$work/odd.rc"

python3 -I - "$work" "$stage" "$validated" <<'PY'
import json, sys, pathlib, re, xml.etree.ElementTree as ET
work = pathlib.Path(sys.argv[1]); stage = pathlib.Path(sys.argv[2]); validated = sys.argv[3]
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def read(name):
    p = work / name
    return p.read_text() if p.exists() else ""
def tree(name):
    return {tuple(l.split(" ", 1)) for l in read(name).splitlines() if l}
home = work / "home"; prefix = home / ".local"; kept = work / "installed"

# The install: what it put down, and that it said so.
installed = tree("after-install.txt")
files = {p for k, p in installed if k == "F"}; dirs = {p for k, p in installed if k == "D"}
rel = lambda p: "./.local/" + p
expected = {rel(p.relative_to(stage).as_posix()) for p in stage.rglob("*") if p.is_file()
            and p.relative_to(stage).parts[0] in ("bin", "share")}
expected |= {rel("share/licenses/ectoshell/" + p.relative_to(stage / "licenses").as_posix()) for p in (stage / "licenses").rglob("*") if p.is_file()}
expected |= {rel("share/licenses/ectoshell/LICENSE"), rel("share/ectoshell/install-manifest")}
check(files == expected, f"the install must put down exactly the staged programs, entry, icons and licenses, plus its list; missing {sorted(expected - files)}, extra {sorted(files - expected)}")
install_log = read("install.log")
for name in ("bin/ectoshell", "bin/ectoshell-statusline", "share/applications/", "share/icons/hicolor/", "share/licenses/ectoshell/"):
    check(str(prefix / name) in install_log, f"the install must say where it put {name}")
manifest_file = kept / "share/ectoshell/install-manifest"
manifest = manifest_file.read_text() if manifest_file.exists() else ""
listed = {l[2:] for l in manifest.splitlines() if l.startswith("F ")}
check({"./.local/" + p for p in listed} == files, "the install's own list must name exactly the files it put down")

# The menu entry.
entries = sorted((kept / "share/applications").glob("*.desktop"))
check(len(entries) == 1, f"the install must put one menu entry in share/applications, it put {[e.name for e in entries]}")
entry = entries[0] if entries else kept / "share/applications/missing.desktop"
text = entry.read_text() if entry.exists() else ""
keys = dict(l.split("=", 1) for l in text.splitlines() if "=" in l and not l.startswith("#"))
check(validated != "failed", "desktop-file-validate rejects the entry: " + read("validate.log").strip())
check(keys.get("Exec") == str(prefix / "bin/ectoshell"), f"Exec must be the installed program's full path, it is {keys.get('Exec')!r}")
check(keys.get("TryExec") == str(prefix / "bin/ectoshell"), f"TryExec must be the installed program's full path, it is {keys.get('TryExec')!r}")
check((kept / "bin/ectoshell").is_file() and (kept / "bin/ectoshell").stat().st_mode & 0o111 == 0o111, "the installed program must be executable")
check("TerminalEmulator" in keys.get("Categories", "").split(";"), "the entry must be in the TerminalEmulator category")
# The window's name for the desktop (Wayland's app id) must be this file's name: that is how KDE finds the icon.
appid = read("appid.txt").strip()
check(appid != "" and entry.name == appid + ".desktop", f"the menu entry's file name must be the app id the window gives the desktop ({appid!r}), it is {entry.name!r}")
# The icon the entry names must be there, and be the mark's own files, whole.
icon = keys.get("Icon", "")
for size, source in (("scalable", "ectoshell-app.svg"), ("16x16", "ectoshell-app-small.svg")):
    installed_icon = kept / "share/icons/hicolor" / size / "apps" / (icon + ".svg")
    check(installed_icon.is_file(), f"the icon {icon!r} must be installed in hicolor/{size}/apps")
    if installed_icon.is_file():
        data = installed_icon.read_bytes()
        check(data == (stage / "share/icons/hicolor" / size / "apps/ectoshell.svg").read_bytes(), f"the installed {size} icon must be the staged one, byte for byte")
        try:
            root = ET.fromstring(data)
            check(root.get("viewBox") == "0 0 64 64", f"the {size} icon must keep the mark's whole 64 unit drawing")
        except ET.ParseError as e:
            check(False, f"the {size} icon is not readable as SVG: {e}")

# Running it.
screen = read("screen.txt")
check("stranger-42" in screen, "the terminal must run a command: " + repr(screen[-200:]))
check("claude was not found on PATH" in screen.replace("\n", ""), "asking for Claude Code where it is not installed must say so plainly")
state = json.loads(read("claude.json") or "{}")
check(state.get("status") == "none", f"with no Claude Code the session must show no status, got {state.get('status')!r}")
check((work / "runs.json").exists(), "the session's runs must be readable")
log = [l for l in read("app.log").splitlines() if l.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:5]))

# The uninstall: every file the install put down is gone, it took nothing else, and no folder it made is left empty.
before, after = tree("after-run.txt"), tree("after-uninstall.txt")
left = sorted(p for k, p in after if k == "F" and p in files)
check(not left, f"the uninstall left {len(left)} installed files behind: {left[:5]}")
took = sorted(p for k, p in before - after if p not in files and p not in dirs)
check(not took, f"the uninstall removed things the install did not put down: {took[:5]}")
# The prefix folder itself is the person's choice, so it is not one of the folders the install made.
dirs_left = sorted(p for k, p in after if k == "D" and p in dirs and p != "./.local" and not any(q.startswith(p + "/") for _, q in after))
check(not dirs_left, f"the uninstall left empty folders it had made: {dirs_left[:5]}")
check("Removed Ectoshell" in read("uninstall.log"), "the uninstall must say what it removed")
check(read("uninstall-again.rc").strip() == "1" and "no Ectoshell install was found" in read("uninstall-again.log"), "uninstalling where nothing is installed must fail and say so")

# The packager's way.
root_after = tree("root-after-install.txt")
root_files = {p for k, p in root_after if k == "F"}
check(root_files and all(p.startswith("./usr/") for p in root_files), "with DESTDIR, every file must be under DESTDIR/PREFIX")
rentry = {k: v for k, _, v in (l.partition("=") for l in read("root-entry.desktop").splitlines()) if k and not k.startswith("#")}
check(rentry.get("Exec") == "/usr/bin/ectoshell" and rentry.get("TryExec") == "/usr/bin/ectoshell", f"with DESTDIR the entry must name the program as it will be, /usr/bin/ectoshell, not a path in the packaging folder: {rentry.get('Exec')!r}")
check("Replacing the Ectoshell already installed" in read("destdir-install-2.log"), "a second install must say it replaces the first")
check(not any(k == "F" for k, p in tree("root-after-uninstall.txt")), "the uninstall with DESTDIR left files behind: " + str(sorted(p for k, p in tree("root-after-uninstall.txt") if k == "F")[:5]))
check(read("odd.rc").strip() == "2" and "special character" in read("odd.log") and not any((work / "odd prefix").iterdir()), "a PREFIX with a space must be refused before anything is written")

if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
ran = sorted(p for k, p in before if k == "F" and p not in files)
print(f"ok: the staged folder installed ({len(files)} files) into an empty home and ran from there with only the system's programs; the entry is named {entry.name} like the app id {appid!r}; "
      f"desktop-file-validate {validated}; uninstalling left nothing behind, and PREFIX with DESTDIR installed twice and uninstalled clean; running the app left {len(ran)} files in that home" + (": " + ", ".join(pathlib.Path(p).name for p in ran[:6]) if ran else ""))
PY
