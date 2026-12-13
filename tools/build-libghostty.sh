#!/usr/bin/env bash
# Fetch libghostty-vt's signed source release, check both signatures, and build it into vendor/prefix at the
# repository's root.
# Needs: zig 0.17.x on PATH, curl, tar, python3 with the "cryptography" package.
# Follows PACKAGING-LIBGHOSTTY.md of the same release (offline build from the dependency tarball).
set -euo pipefail

VERSION=1.0.1
KEY=RWQlAjJC23149WL2sEpT/l0QKy7hMIFhYdQOFy0Z7z7PbneUgvlsnYcV   # Ghostty's release key, from PACKAGING-LIBGHOSTTY.md
BASE=https://release.files.ghostty.org/libghostty-vt/$VERSION

here=$(cd "$(dirname "$0")" && pwd)
vendor=$here/../vendor
mkdir -p "$vendor/dl" && cd "$vendor/dl"

for f in libghostty-vt-$VERSION.tar.gz libghostty-vt-$VERSION-deps.tar.gz; do
  [ -f "$f" ] || curl -fsSL -O "$BASE/$f"
  [ -f "$f.minisig" ] || curl -fsSL -O "$BASE/$f.minisig"
  python3 -I "$here/minisign_verify.py" "$KEY" "$f"
done

rm -rf "$vendor/src" "$vendor/prefix" "$vendor/zig-cache"
mkdir -p "$vendor/src"
tar -xzf libghostty-vt-$VERSION.tar.gz -C "$vendor/src"
tar -xzf libghostty-vt-$VERSION-deps.tar.gz -C "$vendor/src"

cd "$vendor/src/libghostty-vt-$VERSION"
ZIG_GLOBAL_CACHE_DIR="$vendor/zig-cache" zig build \
  --prefix "$vendor/prefix" \
  --system "../libghostty-vt-$VERSION-deps" \
  -Doptimize=ReleaseFast \
  -Dcpu=baseline
ls -l "$vendor/prefix/lib"
