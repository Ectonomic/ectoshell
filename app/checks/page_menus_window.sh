#!/usr/bin/env bash
# Check: the same as page_menus.sh, with the page in the window's own scene, as it is while the desktop shows the
# window (Qt's own path for menus, input methods and drops).
PANEL_MODE=window exec bash "$(dirname "$0")/page_menus.sh"
