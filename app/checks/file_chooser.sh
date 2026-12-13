#!/usr/bin/env bash
# Check: the app's own file chooser. A page in a file has four file inputs (one file, several, pictures and PDFs only, and
# a folder); the real pointer presses them through the window, which is not shown, and the chooser's own window is worked
# with real pointer and key events (`file_chooser/check_steps.py` says what must be so). The home folder is the check's
# own, made up here with its own Desktop, Documents and Downloads (a folder that cannot be read among them, and eighty
# files in one), and so is the desktop's list of which names belong to which type: the person's folders and lists are
# never read. CHOOSER_STEPS=keys runs the keyboard alone (`file_chooser_keys.sh`). KEEP=<folder> keeps the pictures.
# Needs the release build and python3. PANEL_MODE=window runs it with the page in the window's own scene
# (`file_chooser_window.sh`).
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
steps_name=${CHOOSER_STEPS:-steps}
home=$work/home
mkdir -p "$home/Desktop" "$home/Downloads" "$home/Documents/subdir/deeper" "$home/Documents/locked" "$work/share/mime"
printf 'alpha' > "$home/Documents/alpha.txt"
head -c 20 /dev/zero > "$home/Documents/Beta.png"
head -c 2000 /dev/zero > "$home/Documents/big.bin"
head -c 300 /dev/zero > "$home/Documents/gamma.pdf"
head -c 40 /dev/zero > "$home/Documents/notes.md"
head -c 7 /dev/zero > "$home/Documents/scene.madeup"
printf 'hidden' > "$home/Documents/.hidden.txt"
printf 'inner file\n' > "$home/Documents/subdir/inner.txt"
printf 'x\n' > "$home/Documents/subdir/deeper/x.txt"
printf 'x' > "$home/Documents/locked/inside"
chmod 000 "$home/Documents/locked"
for n in $(seq -w 1 80); do printf 'file %s' "$n" > "$home/Downloads/f$n.txt"; done
# (Times set by hand, so a sort by time has an order that does not depend on how fast the files were made.)
touch -d '2026-01-01 10:00' "$home/Documents/alpha.txt"
touch -d '2026-03-01 10:00' "$home/Documents/Beta.png"
touch -d '2026-02-01 10:00' "$home/Documents/big.bin"
touch -d '2026-05-01 10:00' "$home/Documents/gamma.pdf"
touch -d '2026-04-01 10:00' "$home/Documents/notes.md"
touch -d '2026-06-01 10:00' "$home/Documents/scene.madeup"
# The desktop's list of names for types, made up: it names an ending no real list has.
cat > "$work/share/mime/globs2" <<'EOF'
# A made-up list, in shared-mime-info's form.
50:image/png:*.png
50:image/jpeg:*.jpg
50:image/jpeg:*.jpeg
50:image/x-made-up:*.madeup
50:application/pdf:*.pdf
EOF
cleanup_files() { chmod 755 "$home/Documents/locked" 2>/dev/null || true; }
trap 'cleanup_files; cleanup' EXIT
cp "$here/file_chooser/page.html" "$work/page.html"
page_env="XDG_DATA_DIRS=$work/share:/usr/share"
page_run "$here/file_chooser/$steps_name.json" "file://$work/page.html"
cleanup_files
python3 -I "$here/file_chooser/check_$steps_name.py" "$work"
