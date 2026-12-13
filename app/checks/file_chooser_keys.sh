#!/usr/bin/env bash
# Check: the app's own file chooser worked with the keyboard alone (see file_chooser.sh, which this runs with the
# keyboard's steps and what they must show: `file_chooser/keys.json` and `file_chooser/check_keys.py`).
CHOOSER_STEPS=keys exec bash "$(dirname "$0")/file_chooser.sh"
