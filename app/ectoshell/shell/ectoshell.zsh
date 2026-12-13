# Ectoshell's setup for zsh.
#
# Ectoshell starts zsh with ZDOTDIR set to a folder that holds this file as its .zshenv, so zsh reads it first. It
# puts ZDOTDIR back as it was, reads the person's own .zshenv, and zsh then goes on to the person's own .zshrc and
# the rest as it always does. At the first prompt, after all of that, it adds the marks Ectoshell's terminal reads to
# know where each command's output starts and how the command ended (the marks most terminals read: OSC 133).
# Nothing of the person's own setup is changed on disk, and a shell started any other way never sees this file.
# (The way in through ZDOTDIR is the one other terminals use for zsh too: Kitty, Ghostty, VS Code.)

if [[ -n "${ECTOSHELL_ZDOTDIR+x}" ]]; then
    'builtin' 'export' ZDOTDIR="$ECTOSHELL_ZDOTDIR"
    'builtin' 'unset' ECTOSHELL_ZDOTDIR
else
    'builtin' 'unset' ZDOTDIR
fi
'builtin' 'typeset' __ectoshell_file="${ZDOTDIR-$HOME}/.zshenv"
[[ ! -r "$__ectoshell_file" ]] || 'builtin' 'source' -- "$__ectoshell_file"
'builtin' 'unset' __ectoshell_file

if [[ -o interactive && -z "${__ectoshell_marks-}" ]]; then
    'builtin' 'typeset' -g __ectoshell_marks=1
    # The setting is this shell's own: a shell started inside it is not told.
    [[ -z "${ECTOSHELL_PROMPT-}" ]] || 'builtin' 'typeset' +x ECTOSHELL_PROMPT

    # Ectoshell's own prompt: the folder and the branch in a quiet ink, and the command beside them on the same
    # line in bold, with no prompt sign. It is set before every prompt, so a prompt theme does not undo it. The
    # settings' "Keep my own prompt" leaves it out (ECTOSHELL_PROMPT is then not set).
    __ectoshell_head() {
        'builtin' 'local' branch here
        branch=$(GIT_OPTIONAL_LOCKS=0 command git branch --show-current 2>/dev/null) || branch=
        [[ -n "$branch" ]] || branch=$(GIT_OPTIONAL_LOCKS=0 command git rev-parse --short HEAD 2>/dev/null) || branch=
        here=${branch:+  git:($branch)}
        # A Python environment that is switched on names itself in a prompt; it is named here in its place.
        [[ -z "${VIRTUAL_ENV-}" ]] || here+="  (${VIRTUAL_ENV:t})"
        PS1=$'%{\e[90m%}%~'"${here//\%/%%}"$'%{\e[0m%}  %{\e[1m%}'
        RPS1= RPROMPT=
    }

    # Before each prompt, after every other hook (a prompt theme may have written the prompt anew): the command
    # before it has ended, with this exit code, a prompt starts here, and the prompt ends with the mark that says
    # the typed command starts there. A hook added later is let go first: this one moves to the end again.
    __ectoshell_prompt() {
        'builtin' 'local' code=$?
        if [[ ${precmd_functions[-1]} != __ectoshell_prompt ]]; then
            precmd_functions=(${precmd_functions:#__ectoshell_prompt} __ectoshell_prompt)
        fi
        'builtin' 'printf' '\033]133;D;%s\007\033]133;A\007' "$code"
        [[ -z "${ECTOSHELL_PROMPT-}" ]] || __ectoshell_head
        # (A prompt that ends in a bare % would join the mark's own; it is doubled first.)
        [[ $PS1 == *[^%]% || $PS1 == % ]] && PS1=$PS1%
        [[ $PS1 == *$'%{\e]133;B\a%}' ]] || PS1=$PS1$'%{\e]133;B\a%}'
        return $code
    }

    # When a command has been taken, before it runs: its output starts here (and the bold it was typed in ends).
    __ectoshell_ran() {
        [[ -z "${ECTOSHELL_PROMPT-}" ]] || 'builtin' 'printf' '\033[0m'
        'builtin' 'printf' '\033]133;C\007'
    }

    # Added once the person's own setup has run, at the first prompt.
    __ectoshell_start() {
        'builtin' 'typeset' -ag precmd_functions preexec_functions
        precmd_functions=(${precmd_functions:#__ectoshell_start} __ectoshell_prompt)
        preexec_functions+=(__ectoshell_ran)
        'builtin' 'unfunction' __ectoshell_start
        __ectoshell_prompt
    }
    'builtin' 'typeset' -ag precmd_functions
    precmd_functions+=(__ectoshell_start)
fi
