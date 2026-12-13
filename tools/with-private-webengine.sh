#!/usr/bin/env bash
# Run a command against the Qt WebEngine built into vendor/qtwebengine/prefix, in place of the system's.
# Example: tools/with-private-webengine.sh app/target/release/ectoshell
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
prefix=${ECTO_WEBENGINE_PREFIX:-$here/../vendor/qtwebengine/prefix}
# Chromium refuses to open files through a path with ".." in it, so the path is made plain first.
prefix=$(cd "$prefix" 2>/dev/null && pwd) || { echo "no private Qt WebEngine (build and install it first)"; exit 2; }
lib=$prefix/lib64
[ -e "$lib/libQt6WebEngineCore.so.6" ] || { echo "no private Qt WebEngine at $prefix (build and install it first)"; exit 2; }
export LD_LIBRARY_PATH="$lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export QML_IMPORT_PATH="$lib/qt6/qml${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
export QTWEBENGINEPROCESS_PATH="$lib/qt6/libexec/QtWebEngineProcess"
export QTWEBENGINE_RESOURCES_PATH="$prefix/share/qt6/resources"
export QTWEBENGINE_LOCALES_PATH="$prefix/share/qt6/translations/qtwebengine_locales"
exec "$@"
