#!/usr/bin/env bash
# Check: the same as page_permission.sh, with the page in the window's own scene.
PANEL_MODE=window exec bash "$(dirname "$0")/page_permission.sh"
