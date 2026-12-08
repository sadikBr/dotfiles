#!/bin/bash
# Switch to an Omarchy theme without the desktop keeping the old wallpaper.
#
#   switch-theme.sh <theme>
#
# Omarchy points the background at current/theme/backgrounds/<file>, a path
# that stays the same from theme to theme. When two themes name their
# wallpapers alike (a light and a dark copy of one theme usually do), the
# shell's background layer takes the new file for the one it already shows and
# keeps the old picture: a light theme on a dark wallpaper.
#
# omarchy-theme-set starts a theme on the wallpaper it remembers for it, and
# takes a remembered path outside current/theme as it is. So before the switch
# that memory is pointed at the same wallpaper in the theme's own folder, a
# path that belongs to this theme alone and always holds the same picture.

set -u

theme=${1:-}
[[ -n $theme && $theme != .* && $theme != */* ]] || { echo "usage: switch-theme.sh <theme>" >&2; exit 2; }

state="$HOME/.local/state/omarchy"
current_dir="$state/current/theme/backgrounds"
memory="$state/theme-backgrounds/$theme"
user_theme="$HOME/.config/omarchy/themes/$theme"
stock_theme="${OMARCHY_PATH:-/usr/share/omarchy}/themes/$theme"
packaged_theme="${OMARCHY_PACKAGED_THEMES_PATH:-/usr/share/omarchy/themes}/$theme"

# Reapplying the theme already on would only move on to its next wallpaper.
if [[ $(cat "$state/current/theme.name" 2>/dev/null) == "$theme" ]]; then
  exit 0
fi

is_still() {
  [[ ${1,,} =~ \.(jpg|jpeg|png|gif|bmp|webp)$ ]]
}

is_media() {
  [[ ${1,,} =~ \.(jpg|jpeg|png|gif|bmp|webp|mp4|m4v|mov|webm|mkv|avi)$ ]]
}

# A theme cloned from git may not hand over a symlink: omarchy-theme-set skips
# them there, since one can point at any file.
from_repo() {
  [[ ! -L $user_theme && -d $user_theme/.git ]]
}

# Where a wallpaper of the theme lives, the way omarchy-theme-set layers it:
# the user's folder over Omarchy's, over the packaged stills.
source_of() {
  local name="$1" file
  file="$user_theme/backgrounds/$name"
  if [[ -f $file ]] && ! { from_repo && [[ -L $file ]]; }; then
    printf '%s\n' "$file"; return
  fi
  for file in "$stock_theme/backgrounds/$name" "$packaged_theme/backgrounds/$name"; do
    [[ -f $file ]] && { printf '%s\n' "$file"; return; }
  done
  return 1
}

# The wallpaper names the switch will stage into current/theme/backgrounds.
staged_names() {
  local dir file
  for dir in "$stock_theme/backgrounds" "$packaged_theme/backgrounds" "$user_theme/backgrounds"; do
    for file in "$dir"/*; do
      [[ -f $file ]] && is_media "$file" && printf '%s\n' "${file##*/}"
    done
  done | sort -u
}

# The wallpaper the switch would pick inside current/theme, by name, or nothing
# when it will pick a file elsewhere (one of the user's own backgrounds).
staged_choice() {
  local remembered file
  remembered=$(cat "$memory" 2>/dev/null)

  # A name the theme no longer has falls through to the first, as there.
  if [[ $remembered == "$current_dir/"* ]] && staged_names | grep -qxF -- "${remembered##*/}"; then
    printf '%s\n' "${remembered##*/}"
    return
  fi
  [[ -n $remembered && $remembered != "$current_dir/"* && -f $remembered ]] && return

  # The user's own backgrounds for the theme sort ahead of the theme's.
  for file in "$HOME/.config/omarchy/backgrounds/$theme"/*; do
    [[ -f $file ]] && is_media "$file" && return
  done
  staged_names | head -n 1
}

name=$(staged_choice)
if [[ -n $name ]] && is_still "$name" && source=$(source_of "$name"); then
  mkdir -p "${memory%/*}"
  printf '%s\n' "$source" >"$memory.tmp.$$" && mv -f "$memory.tmp.$$" "$memory"
fi

# Its own session, so the switch finishes even if the shell reloads the plugin.
exec setsid -w omarchy-theme-set "$theme" </dev/null
