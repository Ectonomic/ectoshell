#!/usr/bin/env bash
# Check: nothing in a staged package names the machine it was built on. Looks through every file for the
# builder's home folder, any /home/ path, their user name as part of a path or an address, and the machine's
# name. The words are read from the machine the check runs on, never typed here.
# Given the tarball made from the staged folder, it also fails if any entry in the tarball is owned by anything
# other than user 0 and group 0 (tar records the builder's login name as the owner unless told otherwise).
# usage: tools/check_package.sh <staged folder> [<tarball>]
set -euo pipefail
stage=${1:?the staged folder}
tarball=${2:-}
user=$(id -un); host=$(hostname -s 2>/dev/null || hostname)
found=0
while IFS= read -r -d '' file; do
  hits=$(strings -n 5 "$file" | grep -E -e "/home/" -e "$(printf '%s' "$HOME" | sed 's/[.[\*^$]/\\&/g')" -e "/$user/" -e "$user@" -e "@$host" -e "(^|[^[:alnum:]])$host([^[:alnum:]]|\$)" | sort -u | head -5 || true)
  if [ -n "$hits" ]; then
    found=1
    echo "FAILED: ${file#"$stage"/} names this machine or its user:"; printf '%s\n' "$hits" | cut -c1-160 | sed 's/^/   /'
  fi
done < <(find "$stage" -type f -print0)
if [ -n "$tarball" ]; then
  # --numeric-owner prints the recorded ids, whatever this machine's passwd file says; each line is "mode uid/gid ...".
  owned=$(tar --numeric-owner -tvzf "$tarball" | awk '$2 != "0/0" && shown++ < 5 {print $2, $NF}')
  if [ -n "$owned" ]; then
    found=1
    echo "FAILED: ${tarball##*/} has entries not owned by 0/0 (owner/group, then the entry):"; printf '%s\n' "$owned" | sed 's/^/   /'
  fi
fi
[ "$found" = 0 ] || exit 1
echo "ok: nothing in $(find "$stage" -type f | wc -l) packaged files names the machine or the user that built them${tarball:+, and every entry of ${tarball##*/} is owned by 0/0}"
