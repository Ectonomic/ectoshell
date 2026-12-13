#!/usr/bin/env bash
# Check: the same as blocks.sh, with fish as the person's shell (see blocks.sh; ECTO_CHECK_FISH names a fish that is
# not on PATH).
exec bash "$(dirname "$0")/blocks.sh" fish
