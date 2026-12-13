# Ectoshell's setup for bash.
#
# Ectoshell starts bash with this file as its startup file (bash --rcfile), so the file first reads what bash would
# have read by itself, and then adds the marks Ectoshell's terminal reads to know where each command's output
# starts and how the command ended (the marks most terminals read: OSC 133). Nothing of the person's own setup is
# changed on disk, and a shell started any other way never sees this file.

if [ -r "$HOME/.bashrc" ]; then
    . "$HOME/.bashrc"
fi

case $- in
    *i*) ;;
    *) return ;;
esac

if [ -z "${__ectoshell_marks-}" ]; then
    __ectoshell_marks=1

    # Before each prompt: the command before it has ended, with this exit code, and a prompt starts here. The
    # exit code is handed on, so the person's own prompt still sees it.
    __ectoshell_prompt() {
        local code=$?
        printf '\033]133;D;%s\007\033]133;A\007' "$code"
        return "$code"
    }

    # Ectoshell's own prompt: the folder and the branch in a quiet ink, and the command beside them on the same
    # line in bold, with no prompt sign (one line, as in any shell; the mock drew the folder on a line of its own,
    # which read as belonging to the command above it). It is set before every prompt, so a prompt theme does not undo
    # it. The settings' "Keep my own prompt" leaves it out (ECTOSHELL_PROMPT is then not set).
    __ectoshell_head() {
        local branch
        branch=$(GIT_OPTIONAL_LOCKS=0 git branch --show-current 2>/dev/null) || branch=
        [ -n "$branch" ] || branch=$(GIT_OPTIONAL_LOCKS=0 git rev-parse --short HEAD 2>/dev/null) || branch=
        __ectoshell_git=${branch:+  git:($branch)}
        # A Python environment that is switched on names itself in a prompt; it is named here in its place.
        __ectoshell_env=${VIRTUAL_ENV:+  (${VIRTUAL_ENV##*/})}
        PS1='\[\033[90m\]\w${__ectoshell_git}${__ectoshell_env}\[\033[0m\]  \[\033[1m\]'
    }
    # The setting is this shell's own: a shell started inside it is not told.
    declare +x ECTOSHELL_PROMPT 2>/dev/null

    # After everything else that runs before a prompt (a prompt theme may have written the prompt anew): the
    # prompt ends with the mark that says the typed command starts there.
    __ectoshell_typed() {
        local code=$?
        [ -z "${ECTOSHELL_PROMPT-}" ] || __ectoshell_head
        case $PS1 in
            *'\[\033]133;B\007\]') ;;
            *) PS1="${PS1-}"'\[\033]133;B\007\]' ;;
        esac
        return "$code"
    }

    if [[ "$(declare -p PROMPT_COMMAND 2>/dev/null)" == "declare -a"* ]]; then
        PROMPT_COMMAND=(__ectoshell_prompt "${PROMPT_COMMAND[@]}" __ectoshell_typed)
    else
        PROMPT_COMMAND="__ectoshell_prompt${PROMPT_COMMAND:+; ${PROMPT_COMMAND%;}}; __ectoshell_typed"
    fi

    # When a command has been taken, before it runs: its output starts here.
    PS0=$'\033]133;C\007'"${PS0-}"
    # (And the bold the command was typed in ends there.)
    [ -z "${ECTOSHELL_PROMPT-}" ] || PS0=$'\033[0m'"$PS0"
fi
