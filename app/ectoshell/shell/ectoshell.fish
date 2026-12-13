# Ectoshell's setup for fish.
#
# Ectoshell starts fish with this file as a command to run once fish has read the person's own configuration
# (fish --init-command). From version 4 fish sends the marks Ectoshell's terminal reads to know where each command's
# output starts and how the command ended (OSC 133) by itself, so this file only sets Ectoshell's own prompt, when
# the settings want it. Nothing of the person's own setup is changed on disk, and a shell started any other way
# never sees this file.

if set -q ECTOSHELL_PROMPT
    # The setting is this shell's own: a shell started inside it is not told.
    set -e ECTOSHELL_PROMPT
    # Ectoshell's own prompt: the folder and the branch in a quiet ink, and the command beside them on the same
    # line, with no prompt sign. The command is typed in fish's own colors.
    function fish_prompt
        set -l here (string replace -r -- '^'(string escape --style=regex -- $HOME)'(?=/|$)' '~' $PWD)
        set -l branch (env GIT_OPTIONAL_LOCKS=0 git branch --show-current 2>/dev/null)
        test -n "$branch"; or set branch (env GIT_OPTIONAL_LOCKS=0 git rev-parse --short HEAD 2>/dev/null)
        set_color brblack
        printf '%s' $here
        test -n "$branch"; and printf '  git:(%s)' $branch
        # A Python environment that is switched on names itself in a prompt; it is named here in its place.
        set -q VIRTUAL_ENV; and printf '  (%s)' (path basename -- $VIRTUAL_ENV)
        set_color normal
        printf '  '
    end
    function fish_right_prompt
    end
    function fish_mode_prompt
    end
end
