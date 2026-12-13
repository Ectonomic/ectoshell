#!/usr/bin/env bash
# Check: the same as full_screen.sh, with the page in the window's own scene, as it is while the desktop shows the
# window (Qt's own path for keys and for the page's size).
PANEL_MODE=window exec bash "$(dirname "$0")/full_screen.sh"
