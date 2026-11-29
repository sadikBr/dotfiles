#!/bin/bash

# Apply my Omarchy customizations to a fresh Omarchy install.
#
#   ./install.sh                  everything except the per-machine display config
#   ./install.sh --machine NAME   also apply machine/NAME/monitors.lua
#   ./install.sh --files-only     only copy the config files, install nothing
#
# Existing files are backed up next to themselves as <name>.bak.<timestamp>
# before being replaced. Safe to run again.

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
stamp=$(date +%s)
machine=""
files_only=0

while (($#)); do
  case "$1" in
    --machine) machine="${2:?--machine needs a name}"; shift 2 ;;
    --files-only) files_only=1; shift ;;
    -h|--help) sed -n '3,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 1 ;;
  esac
done

command -v omarchy >/dev/null || { echo "This is for Omarchy; the omarchy command was not found." >&2; exit 1; }

say() { printf '\n==> %s\n' "$*"; }

# copy_file <source> <target>: back up a differing target, then copy.
copy_file() {
  local source="$1" target="$2"
  mkdir -p "$(dirname "$target")"
  if [[ -e $target ]] && ! cmp -s "$source" "$target"; then
    cp -a "$target" "$target.bak.$stamp"
  fi
  cp -a "$source" "$target"
}

if ((!files_only)); then
  say "Installing packages"
  mapfile -t packages < <(grep -vE '^\s*(#|$)' "$here/packages.txt")
  omarchy pkg add "${packages[@]}"
  mapfile -t aur_packages < <(grep -vE '^\s*(#|$)' "$here/packages-aur.txt")
  omarchy pkg aur add "${aur_packages[@]}"

  if [[ ! -d $HOME/.oh-my-zsh ]]; then
    say "Installing oh-my-zsh"
    git clone --depth 1 https://github.com/ohmyzsh/ohmyzsh.git "$HOME/.oh-my-zsh"
  fi

  if [[ $(getent passwd "$USER" | cut -d: -f7) != */zsh ]]; then
    say "Making zsh the login shell (asks for your password)"
    chsh -s "$(command -v zsh)"
  fi

  if [[ ! -d $HOME/.config/omarchy/plugins/typecraft.omacast ]]; then
    say "Installing the omacast launcher plugin"
    omarchy plugin add https://github.com/typecraft-dev/oma-cast --yes
  fi
  "$HOME/.config/omarchy/plugins/typecraft.omacast/bin/omacast" install || true
fi

say "Copying config files"
while IFS= read -r -d '' source; do
  copy_file "$source" "$HOME/${source#"$here/home/"}"
done < <(find "$here/home" -type f -print0)
chmod +x "$HOME/.local/bin/osk-toggle" "$HOME/.local/bin/osk-auto" "$HOME/.local/bin/tablet-rotate" \
  "$HOME/.config/omarchy/plugins/bsadik.monitor/wm-settings"

if [[ -n $machine ]]; then
  monitors="$here/machine/$machine/monitors.lua"
  [[ -f $monitors ]] || { echo "no $monitors" >&2; exit 1; }
  say "Applying display config for $machine"
  copy_file "$monitors" "$HOME/.config/hypr/monitors.lua"
fi

if ((!files_only)); then
  say "Setting the theme"
  omarchy theme set azure
fi

say "Reloading"
hyprctl reload >/dev/null && hyprctl configerrors
omarchy restart shell >/dev/null 2>&1 || true

cat <<'DONE'

Done. Log out and back in for the zsh login shell.
Not automated (see README.md): fingerprint login, Superwhisper sign-in, git identity.
DONE
