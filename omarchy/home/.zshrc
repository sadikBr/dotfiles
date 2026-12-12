# Omarchy environment (OMARCHY_PATH + PATH)
[[ -r /usr/share/omarchy/default/bash/env-bootstrap ]] && source /usr/share/omarchy/default/bash/env-bootstrap

# History
HISTSIZE=32768
SAVEHIST=32768

# oh-my-zsh. The prompt comes from starship (below), so no oh-my-zsh theme.
export ZSH="$HOME/.oh-my-zsh"
ZSH_THEME=""
plugins=(git sudo)

# Extra completion definitions (zsh-completions package); must precede oh-my-zsh.
fpath=(/usr/share/zsh/site-functions $fpath)

source "$ZSH/oh-my-zsh.sh"

# Omarchy's default environment, aliases, and functions (shared with bash).
source "$OMARCHY_PATH/default/bash/envs"
source "$OMARCHY_PATH/default/bash/aliases"
# Omarchy defines ga/gd as worktree functions; drop the oh-my-zsh git aliases first.
unalias ga gd 2>/dev/null
source "$OMARCHY_PATH/default/bash/functions"

# Tools
command -v mise &>/dev/null && eval "$(mise activate zsh)"
command -v zoxide &>/dev/null && eval "$(zoxide init zsh)"
[[ -f /usr/share/fzf/key-bindings.zsh ]] && source /usr/share/fzf/key-bindings.zsh
if [[ ${TERM:-} != "dumb" ]] && command -v starship &>/dev/null; then
  eval "$(starship init zsh)"
fi

# Add your own exports, aliases, and functions here.
export PATH="$PATH:/home/bsadik/.dotnet/tools"

# Suggestions from history as you type (accept with the right arrow key).
source /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh

# Syntax highlighting; must be loaded last.
source /usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
