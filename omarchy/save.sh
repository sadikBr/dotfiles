#!/bin/bash

# Pull the current state of this machine back into the repo: refreshes every
# file already tracked under home/, and picks up new files inside my own shell
# plugins (~/.config/omarchy/plugins/bsadik.*). Review with `git diff`, then
# commit and push.
#
#   ./save.sh                  refresh home/
#   ./save.sh --machine NAME   also save ~/.config/hypr/monitors.lua to machine/NAME/
#
# A brand-new config file that is not tracked yet has to be copied into home/
# by hand once; after that this script keeps it current.

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
machine=""
[[ ${1:-} == --machine ]] && machine="${2:?--machine needs a name}"

while IFS= read -r -d '' tracked; do
  live="$HOME/${tracked#"$here/home/"}"
  if [[ -f $live ]]; then
    cp -a "$live" "$tracked"
  else
    echo "missing on this machine, left as is: ${tracked#"$here/home/"}" >&2
  fi
done < <(find "$here/home" -type f -print0)

for plugin in "$HOME"/.config/omarchy/plugins/bsadik.*/; do
  [[ -d $plugin ]] || continue
  target="$here/home/.config/omarchy/plugins/$(basename "$plugin")"
  mkdir -p "$target"
  cp -a "$plugin". "$target/"
done
find "$here/home" -name '*.bak.*' -delete

if [[ -n $machine ]]; then
  mkdir -p "$here/machine/$machine"
  cp -a "$HOME/.config/hypr/monitors.lua" "$here/machine/$machine/monitors.lua"
fi

git -C "$here" status --short -- "$here"
