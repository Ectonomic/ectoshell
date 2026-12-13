#!/usr/bin/env bash
# Check: the same as blocks.sh, with zsh as the person's shell (see blocks.sh; ECTO_CHECK_ZSH names a zsh that is
# not on PATH).
exec bash "$(dirname "$0")/blocks.sh" zsh
