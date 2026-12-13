#!/usr/bin/env bash
# Records every animated picture of the README into assets/readme/, one after another.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=$here/../../assets/readme
work=${1:-/tmp/ectoshell-readme}
mkdir -p "$out"
bash "$here/record.sh" warm /dev/null "$work"
for name in ${NAMES:-hero shell media browser chart agents}; do
  bash "$here/record.sh" "$name" "$out/$name.gif" "$work" || echo "failed: $name"
done
