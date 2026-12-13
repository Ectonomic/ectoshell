#!/usr/bin/env bash
# Fetch the browser's inspector (Chromium's DevTools pages, as Qt WebEngine builds them: one file,
# qtwebengine_devtools_resources.pak) for the Qt WebEngine this machine builds Ectoshell against, into
# vendor/inspector/qt-<major>.<minor>/. tools/package.sh ships it inside Ectoshell, so the Browser panel's Inspect works
# on a machine whose own Qt WebEngine came without it, with nothing more to install.
#
# The file comes from the distribution's own package for the installed Qt WebEngine, downloaded as a file and unpacked
# here: nothing is installed and no root is needed. The package's signature is checked against the system's keys
# before it is opened. This script knows Fedora's package (qt6-qtwebengine-devtools); on another system, build Qt
# WebEngine's own `qtwebengine_devtools_resources.pak` and put it in the same folder.
# usage: tools/fetch_inspector.sh
set -euo pipefail
export LC_ALL=C
repo=$(cd "$(dirname "$0")/.." && pwd)
command -v rpm > /dev/null && command -v dnf > /dev/null && command -v rpm2cpio > /dev/null && command -v cpio > /dev/null || {
  echo "fetch_inspector.sh: this needs rpm, dnf, rpm2cpio and cpio (a Fedora system). See the top of the script for other systems." >&2; exit 2; }
installed=$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}' qt6-qtwebengine) || {
  echo "fetch_inspector.sh: Qt WebEngine (qt6-qtwebengine) is not installed here, so there is no version to match." >&2; exit 2; }
version=${installed%%-*}
series=$(printf '%s' "$version" | cut -d. -f1,2)
into=$repo/vendor/inspector/qt-$series
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-inspector.XXXXXX")
trap 'rm -rf "$work"' EXIT
(cd "$work" && dnf -q download "qt6-qtwebengine-devtools-$installed")
package=$(find "$work" -maxdepth 1 -name 'qt6-qtwebengine-devtools-*.rpm' | head -1)
[ -n "$package" ] || { echo "fetch_inspector.sh: no package qt6-qtwebengine-devtools-$installed was found to download." >&2; exit 1; }
rpm -K "$package" | grep -q 'digests signatures OK' || { echo "fetch_inspector.sh: the package's signature did not check out; nothing was unpacked." >&2; exit 1; }
(cd "$work" && rpm2cpio "$package" | cpio -id --quiet '*/qtwebengine_devtools_resources.pak')
file=$(find "$work" -name qtwebengine_devtools_resources.pak -type f | head -1)
[ -n "$file" ] || { echo "fetch_inspector.sh: the package holds no qtwebengine_devtools_resources.pak." >&2; exit 1; }
mkdir -p "$into"
install -m 644 "$file" "$into/qtwebengine_devtools_resources.pak"
printf 'Qt WebEngine %s\nfrom %s\nsha256 %s\n' "$version" "$(basename "$package")" "$(sha256sum "$file" | cut -d' ' -f1)" > "$into/SOURCE"
echo "fetched: $into/qtwebengine_devtools_resources.pak ($(du -h "$file" | cut -f1), Qt WebEngine $version)"
