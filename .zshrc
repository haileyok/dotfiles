# Add deno completions to search path
if [[ ":$FPATH:" != *":/home/pelican/.zsh/completions:"* ]]; then export FPATH="/home/pelican/.zsh/completions:$FPATH"; fi
# If you come from bash you might have to change your $PATH.
# export PATH=$HOME/bin:/usr/local/bin:$PATH
export PATH="$PATH:/usr/sbin:/sbin"

# Ensure nix profile is in PATH (needed on --no-daemon installs)
export PATH="$HOME/.nix-profile/bin:$PATH"

export EDITOR=nvim
export PATH=$PATH:/home/hailey/go/bin
export PATH=$HOME/dotfiles/bin:$PATH
export PATH=:/home/hailey/.local/bin/:$PATH
export PATH="$HOME/.local/bin:$PATH"

# Fix locale warnings from nix binaries (nix glibc lacks locale data)
export LOCALE_ARCHIVE=~/.nix-profile/lib/locale/locale-archive

# REA (github.com/morluto/rea, npm: rea-agents) reverse-engineering
# toolchain: needs a full JDK (JAVA_HOME) and Ghidra 12.1.x via
# GHIDRA_INSTALL_DIR. Both installed via the nix profile. Paths resolve
# through the profile symlink so they survive profile upgrades.
if [ -d ~/.nix-profile/lib/ghidra ]; then
    export GHIDRA_INSTALL_DIR=~/.nix-profile/lib/ghidra
fi
if [ -x ~/.nix-profile/bin/javac ]; then
    export JAVA_HOME=$(readlink -f ~/.nix-profile/bin/javac | sed 's|/bin/javac.*||')
fi

# Do not run terminfo/plugins/zellij setup for non-interactive SSH commands.
# scp and sftp require a completely byte-clean remote session.
if [[ ! -o interactive ]]; then
    return
fi

# Ghostty terminfo for nix zsh (fixes duplicated characters + broken
# zsh-autocomplete over SSH from Ghostty).
#
# Ghostty sets TERM=xterm-ghostty, but remote machines usually lack that
# terminfo entry in the directories *nix* ncurses searches (nix's ncurses
# does not look in /etc/terminfo or other distro paths). With the entry
# unresolvable, zsh/terminfo returns empty capabilities and zsh-autocomplete
# miscounts cursor positions: every typed character appears multiple times
# and autosuggestions render broken (ghostty#3335/#3338).
#
# The compiled entry lives in ~/.terminfo, which every ncurses (nix's
# included) searches by default. setup.sh installs it too, but .zshrc also
# self-heals here so a fresh machine that only ran the minimal symlink list
# (no setup.sh) is covered. Costs one [ -f ] test per shell start.
_zshrc_ghostty_terminfo="$HOME/.terminfo/x/xterm-ghostty"
if [[ "$TERM" == xterm-ghostty* ]] && [[ ! -e "$_zshrc_ghostty_terminfo" ]] \
   && command -v tic >/dev/null 2>&1; then
    _zshrc_terminfo_src="$HOME/dotfiles/terminfo/xterm-ghostty.terminfo"
    if [[ -r "$_zshrc_terminfo_src" ]]; then
        TERMINFO="$HOME/.terminfo" tic -x -o "$HOME/.terminfo" "$_zshrc_terminfo_src" >/dev/null 2>&1
    elif infocmp -x xterm-ghostty >/dev/null 2>&1; then
        # Vendored source unavailable: rebuild from an existing system entry.
        infocmp -x xterm-ghostty | TERMINFO="$HOME/.terminfo" tic -x -o "$HOME/.terminfo" -
    fi
fi
unset _zshrc_ghostty_terminfo _zshrc_terminfo_src

# Enable native Wayland for Electron apps (Slack, Discord, Spotify)
export NIXOS_OZONE_WL=1

# Cursor theme for XWayland apps + terminal-launched programs
# (sway itself picks this up via `seat seat0 xcursor_theme` in sway/config;
# this covers apps that read the env vars directly instead)
export XCURSOR_THEME=Bibata-Modern-Classic
export XCURSOR_SIZE=24

# Set SHELL to nix zsh so zellij uses it for panes
export SHELL="$HOME/.nix-profile/bin/zsh"

export SSH_AUTH_SOCK="$XDG_RUNTIME_DIR/ssh-agent.socket"
[ -S "$SSH_AUTH_SOCK" ] || ssh-agent -a "$SSH_AUTH_SOCK" >/dev/null

# Pin the forwarded SSH agent to a stable path BEFORE exec'ing zellij.
#
# Zellij is client/server: panes inherit the *server's* environment, which is
# frozen at whatever SSH session first created the session. A forwarded agent
# socket dies with its SSH session (Tailscale SSH uses
# /tmp/auth-agent<random>/listener.sock), so panes end up pointing at a socket
# that no longer exists and `ssh -A` appears not to forward anything.
# Symlinking each new login's live socket to a fixed path means panes resolve
# the symlink at connect time and always reach the current agent.
# Gated on SSH_CONNECTION so this is a no-op for local desktop terminals on the
# laptop, where 1Password manages its own agent socket (~/.1password/agent.sock)
# and `sag` may start an ad-hoc ssh-agent. Pinning there would shadow an agent
# something else already owns, and would let an inbound SSH session repoint the
# stable path at a *remote* forwarded agent that dies with that connection.
# Zellij's server environment carries SSH_CONNECTION, so panes still qualify.
if [ -n "$SSH_CONNECTION" ]; then
    if [ -n "$SSH_AUTH_SOCK" ] && [ -S "$SSH_AUTH_SOCK" ] \
       && [ "$SSH_AUTH_SOCK" != "$HOME/.ssh/agent.sock" ]; then
        mkdir -p "$HOME/.ssh"
        ln -sf "$SSH_AUTH_SOCK" "$HOME/.ssh/agent.sock"
    fi
    # -L, not -S: a pane should adopt the stable path even while it is briefly
    # dangling, so the next SSH login that refreshes the symlink retroactively
    # repairs that pane. -S would strand it on a dead socket forever.
    if [ -L "$HOME/.ssh/agent.sock" ]; then
        export SSH_AUTH_SOCK="$HOME/.ssh/agent.sock"
    fi
fi

# Auto-start zellij on interactive SSH login, never for scp/SFTP/remote commands.
if [[ -o interactive ]] && [ -n "$SSH_CONNECTION" ] && [ -z "$ZELLIJ" ]; then
    exec "$HOME/.nix-profile/bin/zellij" attach -c main
fi

eval "$(starship init zsh)"

plugins=(
    git
)

# Set-up FZF key bindings (CTRL R for fuzzy history finder)
source <(fzf --zsh)

# zsh-autocomplete's compdump can outlive a Nix profile upgrade. The dump
# records `autoload -Uz _autocomplete__<fn>` lines naming helper functions from
# whichever plugin version was installed when it was written. After an upgrade
# that renames or drops those helpers, the dump still names them but the files
# are gone from $fpath, so completion errors with
# "_autocomplete__command: function definition file not found".
# Rebuild the dump whenever the profile generation changes.
#
# NOTE: this must be `readlink -f`, not plain `readlink`. ~/.nix-profile is a
# symlink chain: ~/.nix-profile -> ~/.local/state/nix/profiles/profile ->
# profile-N-link -> /nix/store/<hash>-profile. Plain `readlink` stops at the
# first hop, which is the SAME stable path for every generation, so the marker
# always compared equal and the dump was never actually rebuilt. Only the fully
# resolved store path changes per generation.
zsh_profile_target=$(readlink -f "$HOME/.nix-profile" 2>/dev/null || print -r -- "$HOME/.nix-profile")
zsh_compdump="${ZSH_COMPDUMP:-${XDG_CACHE_HOME:-$HOME/.cache}/zsh/compdump}"
zsh_compdump_marker="${zsh_compdump}.dotfiles-profile"
zsh_compdump_stale=0
if [[ ! -r "$zsh_compdump_marker" || "$(<"$zsh_compdump_marker")" != "$zsh_profile_target" ]]; then
    rm -f "$zsh_compdump" "$zsh_compdump.zwc"
    zsh_compdump_stale=1
fi

source ~/.nix-profile/share/zsh-autocomplete/zsh-autocomplete.plugin.zsh

# Record the generation unconditionally. The dump itself is written lazily by
# zsh-autocomplete's precmd hook, i.e. AFTER this file finishes, so testing for
# the dump's existence here would never succeed and we would wipe and fully
# rebuild the dump on every single shell start.
if (( zsh_compdump_stale )); then
    print -r -- "$zsh_profile_target" >| "$zsh_compdump_marker"
fi
unset zsh_profile_target zsh_compdump zsh_compdump_marker zsh_compdump_stale
source ~/.nix-profile/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh
source ~/.nix-profile/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh

bindkey '^f' autosuggest-accept

# Check archlinux plugin commands here
# https://github.com/ohmyzsh/ohmyzsh/tree/master/plugins/archlinux

# Display Pokemon-colorscripts
# Project page: https://gitlab.com/phoneybadger/pokemon-colorscripts#on-other-distros-and-macos
pokemon-colorscripts --no-title -s -r

# fastfetch. Will be disabled if above colorscript was chosen to install
#fastfetch -c $HOME/.config/fastfetch/config-compact.jsonc

# Set-up icons for files/folders in terminal
#alias ls='eza -a --icons'
#alias ll='eza -al --icons'
#alias lt='eza -a --tree --level=1 --icons'

HISTFILE=~/.zsh_history
HISTSIZE=10000
SAVEHIST=10000
setopt appendhistory

alias gco='git checkout'
alias gcrt='git checkout -b'
alias gc='git commit -m'
alias gca='git commit -am'
alias gcurr='git rev-parse HEAD'
alias gcurrcp='git rev-parse HEAD | wl-copy'
alias gpr='gh pr create'
alias gs='git status'
alias gd='git pull'
alias diff='git diff'
alias ga='git add'
alias gp='git pull'

alias tswitch='sudo tailscale switch'
alias ts='sudo tailscale'

alias ghwc='watch -n 3 gh pr checks'
alias ghc='gh pr checks'
alias ghco='gh pr checkout'
# ykman 5.9 moved `oath list` under the accounts subcommand. Keep the
# older command working while delegating every other invocation unchanged.
ykman() {
    if (( $# >= 2 )) && [[ "$1" == oath && "$2" == list ]]; then
        shift 2
        command ykman oath accounts list "$@"
    else
        command ykman "$@"
    fi
}

alias codes='ykman oath accounts code'
alias doaws='eval $(~/bsky/bsky-infra/scripts/aws-setup-env default)'

alias n=nvim

# Power profile shortcuts (laptops only, requires power-profiles-daemon)
alias pps='power-profiles.sh status'
alias ppp='power-profiles.sh performance'
alias ppb='power-profiles.sh balanced'
alias ppsv='power-profiles.sh power-saver'

alias ylq='yarn lint --quiet'

alias sag='eval "$(ssh-agent -s)" && ssh-add'

alias pubip='curl ipv4.icanhazip.com'

alias lsl='ls -l'

alias geoip='uv run --project /home/hailey/bsky/ipres /home/hailey/bsky/ipres/main.py'

alias cat='bat'

# source /usr/share/nvm/init-nvm.sh
# source /etc/profile.d/google-cloud-cli.sh

LC_ADDRESS=en_US.UTF-8
LC_NAME=en_US.UTF-8
LC_MONETARY=en_US.UTF-8
LC_PAPER=en_US.UTF-8
LC_IDENTIFICATION=en_US.UTF-8
LC_TELEPHONE=en_US.UTF-8
LC_MEASUREMENT=en_US.UTF-8
LC_TIME=en_US.UTF-8
LC_NUMERIC=en_US.UTF-8
export LC_ALL=en_US.UTF-8

export YUBIKEY_ACCOUNT=aws

export ANDROID_HOME=$HOME/Android/Sdk
export PATH=$PATH:$ANDROID_HOME/tools

# >>> conda initialize >>>
# !! Contents within this block are managed by 'conda init' !!
# __conda_setup="$('/usr/bin/conda' 'shell.bash' 'hook' 2> /dev/null)"
# if [ $? -eq 0 ]; then
#     eval "$__conda_setup"
# else
#     if [ -f "/usr/etc/profile.d/conda.sh" ]; then
#         . "/usr/etc/profile.d/conda.sh"
#     else
#         export PATH="/usr/bin:$PATH"
#     fi
# fi
# unset __conda_setup
# <<< conda initialize <<<
. "/home/pelican/.deno/env"
# Initialize zsh completions (added by deno install script)
autoload -Uz compinit
compinit
