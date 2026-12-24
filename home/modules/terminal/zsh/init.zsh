# ==================================================================================================
# Zsh init, sourced from programs.zsh.initContent
# ==================================================================================================

# --------------------------------------------------------------------------------------------------
# Shell options
# --------------------------------------------------------------------------------------------------
setopt GLOB_DOTS
setopt NO_CASE_GLOB
setopt NUMERIC_GLOB_SORT
setopt EXTENDED_GLOB

setopt CORRECT
setopt INTERACTIVE_COMMENTS
setopt PUSHD_IGNORE_DUPS
setopt PUSHD_SILENT

# --------------------------------------------------------------------------------------------------
# Completion
# --------------------------------------------------------------------------------------------------
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'
zstyle ':completion:*' menu select
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
zstyle ':completion:*' special-dirs false

# fzf-tab styling. one:accept auto-selects a unique match.
zstyle ':fzf-tab:*' fzf-flags \
  --height=40% \
  --layout=reverse \
  --border \
  --bind=one:accept
zstyle ':fzf-tab:complete:cd:*' fzf-preview 'eza -1 --color=always $realpath'
zstyle ':fzf-tab:complete:ls:*' fzf-preview 'eza -1 --color=always $realpath'

# --------------------------------------------------------------------------------------------------
# Filesystem utilities
# --------------------------------------------------------------------------------------------------
# Load zmv for batch renaming
autoload -U zmv

mkcd() { mkdir -p "$1" && cd "$1"; }

# --------------------------------------------------------------------------------------------------
# Tmux environment
# --------------------------------------------------------------------------------------------------
# Unwrapped @tmux@ skips the wrapper's direnv revert, which this read-only query does not need.
if [[ -n "$TMUX" ]]; then
  _refresh_tmux_env() {
    eval "$(
      @tmux@ show-environment -s 2>/dev/null \
        | grep -E '^(unset )?(VSCODE_|GIT_ASKPASS|CLAUDE_CODE_SSE_PORT|SSH_(CLIENT|CONNECTION|TTY))'
    )"

    # WSL_INTEROP from tmux state can point at a dead socket, causing slow interop and Crashpad
    # errors. Always use the newest socket on disk.
    if [[ -d /run/WSL ]]; then
      local sockets=(/run/WSL/*_interop(N=om))
      ((${#sockets})) && export WSL_INTEROP="${sockets[1]}"
    fi
  }
  precmd_functions+=(_refresh_tmux_env)
  preexec_functions+=(_refresh_tmux_env)
fi

# --------------------------------------------------------------------------------------------------
# Editor selection
# --------------------------------------------------------------------------------------------------
EDITOR=
if [[ -z "$SSH_CONNECTION" || -n "$VSCODE_IPC_HOOK_CLI" ]]; then
  if command -v zed &>/dev/null; then
    EDITOR="zed --wait"
  elif command -v cursor &>/dev/null; then
    EDITOR="cursor editor --wait"
  elif command -v code &>/dev/null; then
    EDITOR="code --wait"
  fi
fi

if [[ -z "$EDITOR" ]]; then
  if command -v nvim &>/dev/null; then
    EDITOR="nvim"
  else
    EDITOR="vim"
  fi
fi

export EDITOR
alias e="$EDITOR"

# --------------------------------------------------------------------------------------------------
# Privilege escalation
# --------------------------------------------------------------------------------------------------
if [[ "$OSTYPE" == darwin* ]]; then
  _sudo_ssh_preauth() {
    if [[ -n "$SSH_CONNECTION" && -n "$TMUX" ]] && ! command sudo -n true 2>/dev/null; then
      command sudo -i true || return
    fi
  }

  function sudo {
    _sudo_ssh_preauth || return
    command sudo "$@"
  }
fi

sudoe() {
  SUDO_EDITOR="$EDITOR" sudo -e "$@"
}

# --------------------------------------------------------------------------------------------------
# Git utilities
# --------------------------------------------------------------------------------------------------
git-retag() {
  local tag=${1:?usage: git-retag <tag>}
  local rc=0
  git ls-remote --exit-code --tags origin "refs/tags/$tag" >/dev/null || rc=$?
  if ((rc == 0)); then
    git push origin --delete "$tag" || return
  elif ((rc != 2)); then
    return "$rc"
  fi
  git tag --force "$tag" && git push origin "refs/tags/$tag"
}
alias gtr="git-retag"
