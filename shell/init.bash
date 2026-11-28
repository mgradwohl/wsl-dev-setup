# shellcheck shell=bash
# Interactive bash setup for C++ development.
# Installed by setup-shell.sh to ~/.config/cppdev-shell/init.bash and sourced
# from a managed block at the end of ~/.bashrc.
#
# Rules this file follows so editor integrations keep working:
#   - prints nothing at startup and never replaces the shell (no exec, no tmux)
#   - does not export CC, CXX or CMAKE_GENERATOR; the cm* helpers pass the
#     toolchain explicitly, so VS Code CMake Tools kits and presets are untouched
#   - no bash-preexec or ble.sh; VS Code injects its own shell integration after
#     ~/.bashrc and coexists with starship's hooks
#   - ~/.inputrc is left alone; readline is configured with `bind` here
#
# Personal overrides belong in ~/.config/cppdev-shell/local.bash (never overwritten).

case $- in
    *i*) ;;
    *) return 0 ;;
esac

CPPDEV_SHELL_DIR="${CPPDEV_SHELL_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/cppdev-shell}"

_cppdev_has() { command -v "$1" >/dev/null 2>&1; }

# ---------------------------------------------------------------- environment
case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) PATH="$HOME/.local/bin:$PATH" ;;
esac

export CMAKE_EXPORT_COMPILE_COMMANDS="${CMAKE_EXPORT_COMPILE_COMMANDS:-ON}"
export CMAKE_COLOR_DIAGNOSTICS="${CMAKE_COLOR_DIAGNOSTICS:-ON}"
export CTEST_OUTPUT_ON_FAILURE="${CTEST_OUTPUT_ON_FAILURE:-1}"
export NINJA_STATUS="${NINJA_STATUS:-[%f/%t %p %es] }"
export GCC_COLORS="${GCC_COLORS:-error=01;31:warning=01;35:note=01;36:caret=01;32:locus=01:quote=01}"
export UBSAN_OPTIONS="${UBSAN_OPTIONS:-print_stacktrace=1}"
export ASAN_OPTIONS="${ASAN_OPTIONS:-detect_leaks=1:strict_string_checks=1:detect_stack_use_after_return=1}"
if _cppdev_has ccache; then
    export CCACHE_DIR="${CCACHE_DIR:-$HOME/.cache/ccache}"
fi

# VS Code starts an interactive shell just to read the environment when it is
# launched from the desktop. It only needs the exports above.
if [[ -n "${VSCODE_RESOLVING_ENVIRONMENT:-}" ]]; then
    return 0
fi

# -------------------------------------------------------------------- history
HISTSIZE=200000
HISTFILESIZE=400000
HISTCONTROL=ignoreboth:erasedups
HISTIGNORE='ls:ll:la:cd:pwd:clear:history:exit'
HISTTIMEFORMAT='%F %T  '
shopt -s histappend cmdhist lithist histverify

# ------------------------------------------------------------- shell options
shopt -s checkwinsize globstar autocd cdspell dirspell checkjobs no_empty_cmd_completion 2>/dev/null

# ------------------------------------------------------------------- readline
# bind needs line editing, which `bash -ic '...'` does not have.
if [[ ":$SHELLOPTS:" == *:emacs:* || ":$SHELLOPTS:" == *:vi:* ]]; then
    bind() { builtin bind "$@" 2>/dev/null; }
    bind 'set completion-ignore-case on'
    bind 'set completion-map-case on'
    bind 'set show-all-if-ambiguous on'
    bind 'set colored-stats on'
    bind 'set colored-completion-prefix on'
    bind 'set mark-symlinked-directories on'
    bind 'set visible-stats on'
    bind 'set menu-complete-display-prefix on'
    bind 'set skip-completed-text on'
    # Up/Down search history for whatever is already typed.
    bind '"\e[A": history-search-backward'
    bind '"\e[B": history-search-forward'
    # Ctrl-Left / Ctrl-Right move by word.
    bind '"\e[1;5D": backward-word'
    bind '"\e[1;5C": forward-word'
    unset -f bind
fi

# ----------------------------------------------------------------- completion
if ! shopt -oq posix && ! declare -F _init_completion >/dev/null &&
    ! declare -F _comp_initialize >/dev/null &&
    [[ -r /usr/share/bash-completion/bash_completion ]]; then
    # shellcheck disable=SC1091
    . /usr/share/bash-completion/bash_completion
fi

# -------------------------------------------------------------------- aliases
if _cppdev_has eza; then
    alias ls='eza --group-directories-first --icons=auto'
    alias ll='eza -l --group-directories-first --icons=auto --git --time-style=long-iso'
    alias la='eza -la --group-directories-first --icons=auto --git --time-style=long-iso'
    alias lt='eza --tree --level=2 --group-directories-first --icons=auto --git-ignore'
else
    alias ls='ls --color=auto --group-directories-first'
    alias ll='ls -lFh'
    alias la='ls -lAFh'
fi
alias grep='grep --color=auto'
alias ip='ip -color=auto'
alias diff='diff --color=auto'
alias ..='cd ..'
alias ...='cd ../..'
alias gs='git status -sb'
alias gd='git diff'
alias gl='git log --oneline --graph --decorate -20'
alias gdb='gdb -q'
_cppdev_has lazygit && alias lg='lazygit'

# Ubuntu ships bat as batcat and fd as fdfind. setup-shell.sh links the short
# names into ~/.local/bin; these cover the case where it has not been run.
_cppdev_has bat || { _cppdev_has batcat && alias bat='batcat'; }
_cppdev_has fd || { _cppdev_has fdfind && alias fd='fdfind'; }

_cppdev_bat=""
if _cppdev_has bat; then _cppdev_bat="bat"; elif _cppdev_has batcat; then _cppdev_bat="batcat"; fi
_cppdev_fd=""
if _cppdev_has fd; then _cppdev_fd="fd"; elif _cppdev_has fdfind; then _cppdev_fd="fdfind"; fi

if [[ -n "$_cppdev_bat" ]]; then
    export BAT_THEME="${BAT_THEME:-ansi}"
    export MANPAGER="sh -c 'col -bx | $_cppdev_bat -l man -p'"
    export MANROFFOPT="-c"
fi

mkcd() { mkdir -p -- "$1" && cd -- "$1" || return; }
# cd to the top of the current git repository.
cdr() {
    local top
    top="$(git rev-parse --show-toplevel 2>/dev/null)" || {
        echo "cdr: not inside a git repository" >&2
        return 1
    }
    cd -- "$top" || return
}

# ------------------------------------------------------------------------ fzf
if _cppdev_has fzf; then
    export FZF_DEFAULT_OPTS="${FZF_DEFAULT_OPTS:---height=45% --layout=reverse --border=rounded --info=inline --color=bg+:#313244,spinner:#f5e0dc,hl:#f38ba8,fg:#cdd6f4,header:#f38ba8 --color=info:#cba6f7,pointer:#f5e0dc,marker:#b4befe,fg+:#cdd6f4,prompt:#cba6f7,hl+:#f38ba8,border:#6c7086}"
    if [[ -n "$_cppdev_fd" ]]; then
        export FZF_DEFAULT_COMMAND="$_cppdev_fd --type f --hidden --follow --exclude .git"
        export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
        export FZF_ALT_C_COMMAND="$_cppdev_fd --type d --hidden --follow --exclude .git"
    fi
    if [[ -n "$_cppdev_bat" ]]; then
        export FZF_CTRL_T_OPTS="--preview '$_cppdev_bat --color=always --style=numbers --line-range=:200 {}'"
    fi
    # Ctrl-R history, Ctrl-T files, Alt-C directories, and ** completion.
    if _cppdev_fzf_init="$(fzf --bash 2>/dev/null)" && [[ -n "$_cppdev_fzf_init" ]]; then
        eval "$_cppdev_fzf_init"
    else
        # shellcheck disable=SC1091
        [[ -r /usr/share/doc/fzf/examples/key-bindings.bash ]] && . /usr/share/doc/fzf/examples/key-bindings.bash
        # shellcheck disable=SC1091
        [[ -r /usr/share/bash-completion/completions/fzf ]] && . /usr/share/bash-completion/completions/fzf
    fi
    unset _cppdev_fzf_init
fi

# --------------------------------------------------------------------- prompt
if _cppdev_has starship && [[ "${TERM:-dumb}" != "dumb" ]]; then
    if [[ -z "${STARSHIP_CONFIG:-}" && ! -e "${XDG_CONFIG_HOME:-$HOME/.config}/starship.toml" &&
        -r "$CPPDEV_SHELL_DIR/starship.toml" ]]; then
        export STARSHIP_CONFIG="$CPPDEV_SHELL_DIR/starship.toml"
    fi
    eval "$(starship init bash)"
fi

# zoxide: `z foo` jumps to the best match, `zi` picks interactively.
_cppdev_has zoxide && eval "$(zoxide init bash)"

# direnv: per-project environments from .envrc.
_cppdev_has direnv && eval "$(direnv hook bash)"

# Konsole semantic prompt marks: Ctrl+Shift+PgUp/PgDn jump between prompts.
# Skipped in VS Code, which injects its own (OSC 633) sequences.
_cppdev_konsole_marks=0
if [[ -n "${KONSOLE_VERSION:-}" && "${TERM_PROGRAM:-}" != "vscode" && "${CPPDEV_KONSOLE_SEMANTIC:-1}" == "1" ]]; then
    _cppdev_konsole_marks=1
    # Appended, not assigned: starship times commands through PS0.
    [[ "${PS0:-}" == *'133;C'* ]] || PS0="${PS0:-}"'\e]133;C\a'
fi

# Runs after the prompt hooks above.
_cppdev_precmd() {
    # Share history between open tabs.
    history -a
    if ((_cppdev_konsole_marks)) && [[ "$PS1" != *'133;A'* ]]; then
        PS1='\[\e]133;A\a\]'"$PS1"'\[\e]133;B\a\]'
    fi
}
case ";${PROMPT_COMMAND:-};" in
    *";_cppdev_precmd;"*) ;;
    *) PROMPT_COMMAND="${PROMPT_COMMAND:+${PROMPT_COMMAND%;};}_cppdev_precmd" ;;
esac

# ------------------------------------------------------------ C++ workflow
if [[ -r "$CPPDEV_SHELL_DIR/cpp-dev.bash" ]]; then
    # shellcheck disable=SC1091
    . "$CPPDEV_SHELL_DIR/cpp-dev.bash"
fi

# ------------------------------------------------------------ user overrides
if [[ -r "$CPPDEV_SHELL_DIR/local.bash" ]]; then
    # shellcheck disable=SC1091
    . "$CPPDEV_SHELL_DIR/local.bash"
fi
