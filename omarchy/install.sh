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

# Sakkal Majalla and Arabic Typesetting are Microsoft fonts with no Arch package,
# and their license does not allow keeping them in this repo. Windows 11 ships
# them in an optional Arabic font pack: a 1.7 MB .cab inside Microsoft's 6 GB
# "Languages and Optional Features" ISO. Only that slice of the ISO is
# downloaded, and the pack and each font are checked against known checksums.
arabic_fonts_iso="https://software-static.download.prss.microsoft.com/dbazure/888969d5-f34g-4e03-ac9d-1f9786c66749/26100.1.240331-1435.ge_release_amd64fre_CLIENT_LOF_PACKAGES_OEM.iso"
arabic_fonts_cab_range="2840422400-2842161478" # LanguagesAndOptionalFeatures/Microsoft-Windows-LanguageFeatures-Fonts-Arab-Package~31bf3856ad364e35~amd64~~.cab
arabic_fonts_cab_sha256="204c65e91f4b84c0afa490ae48f89f1a1be33c199358fdd3384f2b9d999591ff"
arabic_fonts=( # <path under ~/.local/share/fonts> <sha256>
  "sakkal-majalla/majalla.ttf 5efde17f7a74655c34e29d8d88fba2caf261d1dcc7b828615653976b7c0ed0ba"
  "sakkal-majalla/majallab.ttf df26828a562643bcb8e9b4d757d47e0213998db0f35e4cee08ec5ff5f87fd431"
  "arabic-typesetting/arabtype.ttf 101ae78fa1d91abdc629391d6bc7d5ee3421e3bc8640a0b5f4e17b20936be8e9"
)

# install_arabic_fonts: install the fonts above that are missing. Runs in a
# subshell and is called with ||, where set -e does not apply, so each step
# exits on its own failure.
install_arabic_fonts() (
  fonts="$HOME/.local/share/fonts"
  missing=()
  for entry in "${arabic_fonts[@]}"; do
    read -r file sum <<<"$entry"
    [[ $(sha256sum "$fonts/$file" 2>/dev/null) == "$sum "* ]] || missing+=("$entry")
  done
  if ((${#missing[@]} == 0)); then
    echo "Already installed"
    exit 0
  fi

  tmp=$(mktemp -d) || exit 1
  trap 'rm -rf "$tmp"' EXIT
  # --max-filesize stops curl from fetching the whole ISO if the range is ignored
  curl -fsSL --max-filesize 2000000 --range "$arabic_fonts_cab_range" -o "$tmp/fonts.cab" "$arabic_fonts_iso" || exit 1
  [[ $(sha256sum "$tmp/fonts.cab") == "$arabic_fonts_cab_sha256 "* ]] || { echo "the font pack's checksum does not match" >&2; exit 1; }
  for entry in "${missing[@]}"; do
    read -r file sum <<<"$entry"
    # stderr dropped: cabextract warns about padding at the end of this cab
    cabextract -q -p -F "*/${file##*/}" "$tmp/fonts.cab" >"$tmp/font" 2>/dev/null
    [[ $(sha256sum "$tmp/font") == "$sum "* ]] || { echo "${file##*/} is missing from the font pack or does not match" >&2; exit 1; }
    install -Dm644 "$tmp/font" "$fonts/$file" || exit 1
    echo "Installed $file"
  done
  fc-cache -f "$fonts" >/dev/null
)

# The adhan the bsadik.prayer plugin plays: "Azan Madina", Muhammad Marwan
# Qassas at Masjid al-Nabawi. It is someone else's upload with no license, so
# the audio is fetched on each machine instead of being kept in this repo.
madina_adhan_url="https://www.youtube.com/watch?v=eTpJvH8rGCc"
madina_adhan="$HOME/.local/share/omarchy-prayer/adhan.opus"

# install_madina_adhan: download and convert the adhan if it is missing.
install_madina_adhan() (
  if [[ -s $madina_adhan ]]; then
    echo "Already installed"
    exit 0
  fi
  tmp=$(mktemp -d) || exit 1
  trap 'rm -rf "$tmp"' EXIT
  yt-dlp -q --no-playlist -f bestaudio -x --audio-format wav -o "$tmp/src.%(ext)s" "$madina_adhan_url" || exit 1
  mkdir -p "$(dirname "$madina_adhan")" || exit 1
  ffmpeg -hide_banner -loglevel error -y -i "$tmp/src.wav" -af loudnorm=I=-16 -c:a libopus -b:a 96k "$tmp/adhan.opus" || exit 1
  mv "$tmp/adhan.opus" "$madina_adhan" || exit 1
  echo "Installed $madina_adhan"
)

if ((!files_only)); then
  say "Installing packages"
  mapfile -t packages < <(grep -vE '^\s*(#|$)' "$here/packages.txt")
  omarchy pkg add "${packages[@]}"
  mapfile -t aur_packages < <(grep -vE '^\s*(#|$)' "$here/packages-aur.txt")
  omarchy pkg aur add "${aur_packages[@]}"

  say "Removing unwanted stock packages"
  mapfile -t unwanted < <(grep -vE '^\s*(#|$)' "$here/packages-remove.txt")
  omarchy pkg drop "${unwanted[@]}"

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

  say "Installing the Sakkal Majalla and Arabic Typesetting fonts"
  install_arabic_fonts || echo "Could not install them; everything else carries on. Run ./install.sh again later." >&2

  say "Downloading the Madina adhan for the prayer times plugin"
  install_madina_adhan || echo "Could not download it; the plugin plays its bundled adhan until you run ./install.sh again." >&2

  # The Focus panel's downloader fetches Spotify links with spotDL, which has
  # no Arch package to match; uv keeps it in ~/.local/bin, for this user only.
  if ! command -v spotdl >/dev/null && [[ ! -x $HOME/.local/bin/spotdl ]]; then
    say "Installing spotDL for Spotify links in the Focus downloader"
    uv tool install spotdl || echo "Could not install it; Spotify links will say so until it is." >&2
  fi
fi

say "Copying config files"
while IFS= read -r -d '' source; do
  copy_file "$source" "$HOME/${source#"$here/home/"}"
done < <(find "$here/home" -type f -print0)
chmod +x "$HOME/.local/bin/osk-toggle" "$HOME/.local/bin/osk-auto" "$HOME/.local/bin/tablet-rotate" \
  "$HOME/.local/bin/touch-gestures" "$HOME/.local/bin/quran-download" \
  "$HOME/.config/omarchy/plugins/bsadik.monitor/wm-settings"

if [[ -n $machine ]]; then
  monitors="$here/machine/$machine/monitors.lua"
  [[ -f $monitors ]] || { echo "no $monitors" >&2; exit 1; }
  say "Applying display config for $machine"
  copy_file "$monitors" "$HOME/.config/hypr/monitors.lua"
fi

if ((!files_only)); then
  # Lets touch-gestures read the touchscreen (and nothing else) as the seat user.
  rule=/etc/udev/rules.d/72-touchscreen-uaccess.rules
  if ! cmp -s "$here/system$rule" "$rule"; then
    say "Installing the touchscreen udev rule"
    sudo install -m 644 "$here/system$rule" "$rule"
    sudo udevadm control --reload
    sudo udevadm trigger --action=change --subsystem-match=input --property-match=ID_INPUT_TOUCHSCREEN=1
  fi

  # The Auto theme plugin picks light or dark for the time of day. Setting a
  # theme here by hand would look to it like the user's own choice and hold
  # until its next switch (azure at night), so only set one when neither of
  # its pair is on, then clear what it has acted on so it re-applies the
  # schedule once the shell restarts below.
  auto_config="$HOME/.config/omarchy/auto-theme.json"
  auto_state="$HOME/.local/state/omarchy/auto-theme.json"
  light=$(jq -r '.light // "azure"' "$auto_config" 2>/dev/null || echo azure)
  dark=$(jq -r '.dark // "azure-dark"' "$auto_config" 2>/dev/null || echo azure-dark)
  current=$(cat "$HOME/.local/state/omarchy/current/theme.name" 2>/dev/null)
  if [[ $current != "$light" && $current != "$dark" ]]; then
    say "Setting the theme"
    omarchy theme set "$light"
  fi
  if [[ -f $auto_state ]]; then
    jq '.handled = ""' "$auto_state" >"$auto_state.tmp" && mv -f "$auto_state.tmp" "$auto_state"
  fi

  # After the config files, so each app's shortcut lands in hypr/private.lua,
  # which the bindings.lua above loads.
  say "Installing private apps"
  "$here/private-apps.sh" || echo "Some did not install; run ./private-apps.sh again later." >&2

  # About 7 GB, so it runs in the background and keeps going after this
  # script ends; only surahs that are missing are fetched.
  say "Downloading the Quran recitations into ~/Quran in the background"
  systemctl --user reset-failed quran-download.service 2>/dev/null || true
  if systemd-run --user --unit=quran-download --collect --quiet "$HOME/.local/bin/quran-download"; then
    echo "Follow it with: journalctl --user -u quran-download -f"
  else
    echo "Could not start it; run quran-download yourself." >&2
  fi
fi

say "Reloading"
hyprctl reload >/dev/null && hyprctl configerrors
omarchy restart shell >/dev/null 2>&1 || true

cat <<'DONE'

Done. Log out and back in for the zsh login shell.
Not automated (see README.md): fingerprint login, Superwhisper sign-in, git identity.
DONE
