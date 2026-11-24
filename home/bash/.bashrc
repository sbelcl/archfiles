#
# ~/.bashrc
#

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

eval "$(mise activate bash)"

alias grep='grep --color=auto'
if command -v starship >/dev/null 2>&1; then
  eval "$(starship init bash)"
else
  PS1='[\u@\h \W]\$ '
fi

alias ls='eza --icons=auto'
alias ll='eza -lah --icons=auto --git'
alias la='eza -la --icons=auto --git'
alias tree='eza --tree --icons=auto'
alias vim='nvim'

export EDITOR=nvim
export VISUAL=nvim
export SYSTEMD_EDITOR=nvim

# Hermes Agent command
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac
