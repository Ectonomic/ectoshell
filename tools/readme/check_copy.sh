#!/usr/bin/env bash
# The README names what each sentence is about: no "it", "its", "them" or "they" standing in for a noun the reader
# has to work out. This reads the README's prose (fenced code is left out) and fails on any of those words.
#   tools/readme/check_copy.sh [file]     default: README.md at the top of the repository
set -euo pipefail
here=$(cd "$(dirname "$0")/../.." && pwd)
file=${1:-$here/README.md}
found=$(awk '/^[[:space:]]*```/ { code = !code; next } !code { print FILENAME ":" FNR ": " $0 }' "$file" \
  | grep -n -i -w -E "it|its|it's|them|they|their" || true)
if [ -n "$found" ]; then
  echo "FAILED: these lines point at a noun without naming the noun:"
  echo "$found" | sed 's/^[0-9]*://' | cut -c1-200
  exit 1
fi
echo "ok: every sentence in $(basename "$file") names the noun the sentence is about"
