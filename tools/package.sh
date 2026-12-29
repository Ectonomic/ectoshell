#!/usr/bin/env bash
# Build Ectoshell for other people's machines and stage it in dist/: the two programs with the build machine's
# paths taken out of them, the menu entry and icon, the licenses of everything inside them, and install.sh, which
# puts all of that in place from the staged folder alone. It packs the staged folder into the release tarball
# (dist/ectoshell-<version>-linux-<arch>.tar.gz) with owner and group 0/0, so that the builder's login name is not
# recorded in it. Then check the result (tools/check_package.sh) and run it,
# install it and remove it again as a stranger would (tools/stranger_check.sh).
# usage: tools/package.sh            (JOBS=4 sets how many compilers run at once)
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
version=$(grep -m1 '^version' "$repo/app/Cargo.toml" | cut -d'"' -f2)
stage=$repo/dist/ectoshell-$version-linux-$(uname -m)
cargo_home=${CARGO_HOME:-$HOME/.cargo}
# The compilers write the folders they ran in into what they build. These flags write stand-ins instead.
rust_maps="--remap-path-prefix=$repo=ectoshell --remap-path-prefix=$cargo_home=cargo --remap-path-prefix=$HOME=home"
c_maps="-ffile-prefix-map=$repo=ectoshell -ffile-prefix-map=$HOME=home"
export CARGO_TARGET_DIR=$repo/app/target/package
(cd "$repo/app" && RUSTFLAGS="$rust_maps" CFLAGS="$c_maps" CXXFLAGS="$c_maps" LIBCLANG_PATH=${LIBCLANG_PATH:-/usr/lib64} \
  cargo build --release -j "${JOBS:-4}" -p ectoshell -p ecto-claude)

# The mark inside the program (the window's own icon) is a copy of the mark's master; the two must not drift apart.
for drawing in ectoshell ectoshell-small; do
  master="$repo/design/mark/${drawing/ectoshell/ectoshell-app}.svg"
  cmp -s "$master" "$repo/app/ectoshell/icons/$drawing.svg" || {
    echo "FAILED: app/ectoshell/icons/$drawing.svg differs from $master; copy the master over it"; exit 1; }
done
rm -rf "$stage"
mkdir -p "$stage/bin" "$stage/licenses"
install -m 755 "$CARGO_TARGET_DIR/release/ectoshell" "$CARGO_TARGET_DIR/release/ectoshell-statusline" "$stage/bin/"
strip --strip-all "$stage/bin/ectoshell" "$stage/bin/ectoshell-statusline"
# The menu entry and the mark, laid out as they will sit under the install prefix (freedesktop.org Icon Theme
# specification): the master drawing for every size, and the heavier-lined small drawing for sizes under 20 pixels.
install -Dm 644 "$repo/packaging/ectoshell.desktop" "$stage/share/applications/ectoshell.desktop"
install -Dm 644 "$repo/design/mark/ectoshell-app.svg" "$stage/share/icons/hicolor/scalable/apps/ectoshell.svg"
install -Dm 644 "$repo/design/mark/ectoshell-app-small.svg" "$stage/share/icons/hicolor/16x16/apps/ectoshell.svg"
# The browser's inspector, for the Qt WebEngine this build is made against (tools/fetch_inspector.sh fetches it): the
# app uses its own copy where the system's Qt WebEngine came without one, so Inspect needs nothing more installed.
qt_series=$(qtpaths6 --qt-version 2>/dev/null | cut -d. -f1,2)
inspector=$repo/vendor/inspector/qt-$qt_series/qtwebengine_devtools_resources.pak
[ -n "$qt_series" ] && [ -f "$inspector" ] || {
  echo "FAILED: the inspector's file for Qt ${qt_series:-(unknown)} is not in vendor/inspector; run tools/fetch_inspector.sh first"; exit 1; }
install -Dm 644 "$inspector" "$stage/share/ectoshell/inspector/qt-$qt_series/qtwebengine_devtools_resources.pak"
install -m 755 "$repo/tools/install.sh" "$stage/install.sh"
cp "$repo/LICENSE" "$stage/LICENSE"
cp "$repo/app/ectoshell/fonts/LICENSES.md" "$stage/licenses/fonts.md"
cp "$repo/app/ectoshell/fonts/OFL.txt" "$stage/licenses/OFL-geist.txt"
cp "$repo/app/ectoshell/chart/vendor/LICENSE-vega" "$repo/app/ectoshell/chart/vendor/LICENSE-vega-lite" "$stage/licenses/"
# (vendor may be a link to engines built elsewhere, so find follows links; the engine's own license, not its dependencies').
ghostty=$(find -L "$repo/vendor" -maxdepth 4 -name LICENSE -path '*libghostty*' ! -path '*-deps/*' 2>/dev/null | sort | head -1)
[ -n "$ghostty" ] || { echo "FAILED: libghostty's LICENSE was not found under vendor/"; exit 1; }
cp "$ghostty" "$stage/licenses/LICENSE-libghostty"
# The libraries libghostty links into itself, by its own list, with their license files from its signed sources.
python3 -I - "$(dirname "$ghostty")" "$repo/vendor/dl" "$stage/licenses/libghostty-parts" <<'PY'
import glob, json, os, shutil, sys, tarfile
src, dl, out = sys.argv[1:]
parts = [p for p in json.load(open(os.path.join(src, "deps", "libghostty-vt-third-party.json")))["third_party"] if p["use"] == "linked"]
deps = tarfile.open(glob.glob(os.path.join(dl, "libghostty-vt-*-deps.tar.gz"))[0])
names = deps.getnames()
rows = []
for p in parts:
    dest = os.path.join(out, p["name"]); os.makedirs(dest, exist_ok=True)
    licence = lambda n: os.path.basename(n).upper().startswith(("LICENSE", "COPYING", "NOTICE"))
    if p["kind"] == "vendored":
        found = [f for f in glob.glob(os.path.join(src, p["path"], "*")) if licence(f)]
        for f in found: shutil.copy(f, dest)
    else:
        found = [n for n in names if n.count("/") == 2 and n.split("/")[1] == p["hash"] and licence(n)]
        for n in found:
            open(os.path.join(dest, os.path.basename(n)), "wb").write(deps.extractfile(n).read())
    if not found: sys.exit(f"FAILED: no license file for {p['name']}, which libghostty links in")
    rows.append(f"| {p['name']} (inside libghostty-vt) | {p['version']} | {p['license'].replace('-', ' ')} (licenses/libghostty-parts/{p['name']}) |")
open(os.path.join(out, "rows.md"), "w").write("\n".join(rows) + "\n")
PY
cp "$repo/packaging/licenses/LICENSE-chromium-devtools" "$repo/packaging/licenses/LICENSE-lucide" "$stage/licenses/"
cp -r "$repo/packaging/licenses/chromium-devtools-parts" "$stage/licenses/"
# Every crate inside the two programs, with the license its authors state.
(cd "$repo/app" && for crate in ectoshell ecto-claude; do cargo tree --offline --package "$crate" --edges normal --prefix none --format '{p}|{l}'; done) | python3 -I -c '
import sys
rows = set()
for line in sys.stdin:
    # cargo marks a crate it has already listed with "(*)".
    what, _, license = line.strip().removesuffix("(*)").strip().partition("|")
    parts = what.split()
    # A crate of this repository names its own folder after its version; those are Ectoshell itself.
    if len(parts) >= 2 and not any(part.startswith("(/") for part in parts):
        rows.add((parts[0], parts[1].lstrip("v"), license or "not stated"))
print("# What is inside Ectoshell\n\nEctoshell itself is under the MIT license (see LICENSE). It is built with these parts, each under its own license. The list holds every crate the build uses, including ones that only run while building.\n")
print("| Part | Version | License |\n| --- | --- | --- |")
for name, version, license in sorted(rows): print(f"| {name} (Rust crate) | {version} | {license} (licenses/crates/{name}-{version}) |")
open(sys.argv[2], "w").write("".join(f"{n} {v}\n" for n, v, _ in sorted(rows)))
print("| libghostty-vt | 1.0.1 | MIT |\n| Vega-Lite | 6.5.0 | BSD 3-Clause |\n| Vega | 6.4.0 | BSD 3-Clause |\n| Geist and Geist Mono (fonts) | | SIL Open Font License 1.1 (licenses/OFL-geist.txt) |")
print(open(sys.argv[1]).read().rstrip())
print("| Lucide icons (drawn from their path data in the window) | | ISC (licenses/LICENSE-lucide) |")
print("| Chromium DevTools (the Browser panel'"'"'s inspector, as built by Qt WebEngine; one file under share/ectoshell/inspector) | | BSD 3-Clause; the parts inside it are under MIT, BSD, Apache 2.0 and, for axe-core, Mozilla Public License 2.0 (licenses/chromium-devtools-parts) |")
print("\nEctoshell uses the Qt 6 libraries installed on your machine (Quick, WebEngine, Multimedia, DBus) and KDE Frameworks'"'"' KWindowSystem. They are not inside the programs or the package.")
' "$stage/licenses/libghostty-parts/rows.md" "$stage/crates.txt" > "$stage/licenses/THIRD-PARTY.md"
rm "$stage/licenses/libghostty-parts/rows.md"
# Each crate's own license files, from the source cargo built it from (MIT and Apache 2.0 ask for the notice in every copy).
python3 -I "$repo/tools/crate_licenses.py" "$stage/crates.txt" "$stage/licenses/crates"
rm "$stage/crates.txt"
echo "staged: $stage"
# The release tarball. Without --owner, --group and --numeric-owner tar records the builder's login name on every entry.
# --sort=name makes the entry order the same on every machine; gzip -n leaves the file name and time out of the header.
tarball=$stage.tar.gz
tar -C "$(dirname "$stage")" --sort=name --owner=0 --group=0 --numeric-owner -cf - "$(basename "$stage")" | gzip -n -9 > "$tarball"
echo "packed: $tarball"
"$repo/tools/check_package.sh" "$stage" "$tarball"
"$repo/tools/stranger_check.sh" "$stage"
