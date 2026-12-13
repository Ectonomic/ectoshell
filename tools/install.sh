#!/usr/bin/env bash
# Install a staged Ectoshell (the folder tools/package.sh makes; this script is copied into it), or remove it again.
# It needs only that folder: no source tree, no build tools.
#
#   ./install.sh                         install into ~/.local, for you alone, with no root needed
#   sudo ./install.sh PREFIX=/usr/local  install for everyone on the machine
#   PREFIX=/usr DESTDIR=/tmp/pkg ./install.sh    for packagers: put the files under DESTDIR, as if PREFIX were the root
#   ./install.sh --uninstall             remove exactly the files an install put in the same PREFIX and DESTDIR
#
# Where files go (the freedesktop.org Base Directory, Desktop Entry and Icon Theme specifications):
#   PREFIX/bin/                                  the two programs (the app finds its helper beside itself)
#   PREFIX/share/applications/                   the menu entry, named after the app id the window gives the desktop
#   PREFIX/share/icons/hicolor/...               the mark: scalable, and the small drawing for 16 pixel sizes
#   PREFIX/share/licenses/ectoshell/             Ectoshell's license and those of the parts inside it
#   PREFIX/share/ectoshell/install-manifest      what was installed, so that uninstall removes exactly that
set -euo pipefail
export LC_ALL=C
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

mode=install
for arg in "$@"; do
  case $arg in
    --uninstall) mode=uninstall ;;
    PREFIX=*) PREFIX=${arg#PREFIX=} ;;
    DESTDIR=*) DESTDIR=${arg#DESTDIR=} ;;
    -h|--help) sed -n '2,/^set -/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "install.sh: I do not know \"$arg\". Try --help." >&2; exit 2 ;;
  esac
done

given=${PREFIX:+PREFIX=$PREFIX }${DESTDIR:+DESTDIR=$DESTDIR }
if [ -z "${PREFIX:-}" ]; then
  if [ -n "${DESTDIR:-}" ]; then
    echo "install.sh: DESTDIR needs PREFIX too, to say where the files will live after the package is installed (PREFIX=/usr)." >&2; exit 2
  fi
  if [ -z "${HOME:-}" ]; then
    echo "install.sh: your home folder is not known. Set PREFIX to the folder to install into." >&2; exit 2
  fi
  PREFIX=$HOME/.local
fi
prefix=${PREFIX%/}; prefix=${prefix:-/}
destdir=${DESTDIR:-}; destdir=${destdir%/}
case $prefix in /*) ;; *) echo "install.sh: PREFIX must be a full path starting with /, not \"$PREFIX\"." >&2; exit 2 ;; esac
# The desktop entry holds the program's full path, and the Desktop Entry specification makes quoting it a chore. Spaces
# and the characters it reserves are not worth the risk of an entry that quietly fails to start.
if [[ ! $prefix =~ ^[A-Za-z0-9_./+@:,=~-]+$ ]]; then
  echo "install.sh: PREFIX \"$prefix\" contains a space or a special character. Choose a folder with neither." >&2; exit 2
fi
dest=$destdir$prefix
manifest_rel=share/ectoshell/install-manifest
where=$prefix; [ -z "$destdir" ] || where="$prefix (files placed under $destdir)"

# Remove what a manifest lists: its files, then the folders the install made, deepest first and only while empty.
remove_listed() {
  local list=$1 kind rel files=0 lines
  # The list may itself be one of the files it names, so it is read in full before anything is removed.
  lines=$(cat -- "$list")
  while read -r kind rel; do
    case $rel in ''|/*|*..*) echo "install.sh: the list $list holds a path I will not touch: \"$rel\"." >&2; return 1 ;; esac
    if [ "$kind" = F ] && { [ -e "$dest/$rel" ] || [ -L "$dest/$rel" ]; }; then rm -f -- "${dest:?}/$rel"; files=$((files + 1)); fi
  done <<< "$lines"
  while read -r kind rel; do
    [ "$kind" = D ] && rmdir -- "${dest:?}/$rel" 2>/dev/null || true
  done < <(sort -r -k2 <<< "$lines")
  removed=$files
}

if [ "$mode" = uninstall ]; then
  if [ ! -f "$dest/$manifest_rel" ]; then
    echo "install.sh: no Ectoshell install was found in $where (there is no $dest/$manifest_rel). Was Ectoshell installed with another PREFIX or DESTDIR?" >&2
    exit 1
  fi
  removed=0
  remove_listed "$dest/$manifest_rel"
  echo "Removed Ectoshell from $where: $removed files, and the folders the installer made that are now empty."
  exit 0
fi

entry_file=$(find "$here/share/applications" -maxdepth 1 -name '*.desktop' 2> /dev/null | sort | head -1)
[ -x "$here/bin/ectoshell" ] && [ -n "$entry_file" ] || {
  echo "install.sh: $here is not a staged Ectoshell folder. Run the install.sh inside the folder tools/package.sh makes." >&2; exit 1; }

work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-install.XXXXXX")
list=$work/list
: > "$list"
done_ok=0
cleanup() {
  # A stopped install takes back what it had put down, so a failed install leaves nothing half in place.
  if [ "$done_ok" = 0 ]; then
    echo "install.sh: the install stopped; taking back what was placed." >&2
    removed=0; remove_listed "$list" || true
  fi
  rm -rf "$work"
}
trap cleanup EXIT

# An earlier install in the same place is taken out first, so a file this version no longer has does not stay behind.
if [ -f "$dest/$manifest_rel" ]; then
  removed=0; remove_listed "$dest/$manifest_rel"
  echo "Replacing the Ectoshell already installed in $where ($removed files removed first)."
fi

# Make a folder, and write down each folder that did not exist (outside the prefix itself), so uninstall removes only those.
make_dir() {
  local dir=$1 missing=() i
  while [ ! -d "$dir" ] && [ "$dir" != "$dest" ]; do missing+=("$dir"); dir=$(dirname "$dir"); done
  [ -d "$dest" ] || mkdir -p -- "$dest"
  for ((i = ${#missing[@]} - 1; i >= 0; i--)); do
    mkdir -- "${missing[i]}"; printf 'D %s\n' "${missing[i]#"$dest"/}" >> "$list"
  done
}
# put <mode> <source file> <path inside the prefix>
put() {
  make_dir "$dest/$(dirname "$3")"
  printf 'F %s\n' "$3" >> "$list"
  install -m "$1" -- "$2" "$dest/$3"
}

while IFS= read -r -d '' file; do
  rel=${file#"$here"/}
  case $rel in
    bin/*) put 755 "$file" "$rel" ;;
    share/applications/*.desktop)
      # The menu entry names the program by its full path, so it starts from a menu whose PATH lacks the prefix's bin folder.
      sed -e "s|^Exec=ectoshell\$|Exec=$prefix/bin/ectoshell|" -e "s|^TryExec=ectoshell\$|TryExec=$prefix/bin/ectoshell|" "$file" > "$work/entry"
      put 644 "$work/entry" "$rel" ;;
    share/*) put 644 "$file" "$rel" ;;
    LICENSE) put 644 "$file" share/licenses/ectoshell/LICENSE ;;
    licenses/*) put 644 "$file" "share/licenses/ectoshell/${rel#licenses/}" ;;
  esac
done < <(find "$here/bin" "$here/share" "$here/licenses" "$here/LICENSE" -type f -print0 | sort -z)

make_dir "$dest/share/ectoshell"
printf 'F %s\n' "$manifest_rel" >> "$list"
install -m 644 -- "$list" "$dest/$manifest_rel"
done_ok=1

files=$(grep -c '^F ' "$list")
echo "Ectoshell is installed in $where ($files files):"
echo "  programs      $prefix/bin/ectoshell and $prefix/bin/ectoshell-statusline"
echo "  menu entry    $prefix/share/applications/$(basename "$entry_file")"
echo "  icons         $prefix/share/icons/hicolor/ (the Ectoshell icon, scalable, and a small drawing of the icon for 16 pixel sizes)"
echo "  licenses      $prefix/share/licenses/ectoshell/"
echo "  file list     $prefix/$manifest_rel"
echo "To remove Ectoshell again, run: ${given:+$given}$here/install.sh --uninstall"
if [ -n "$destdir" ]; then
  echo "Packagers: refresh the desktop and icon caches in the package's own post-install step; this script does not refresh the caches."
elif [[ ":$PATH:" != *":$prefix/bin:"* ]]; then
  echo "$prefix/bin is not on your PATH, so a terminal will not find \"ectoshell\" by name. The menu entry still starts Ectoshell."
fi
