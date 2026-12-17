#!/bin/bash
# Installs my private apps: the private repositories on my GitHub account
# tagged omarchy-app. Each is cloned into a temporary folder, installed with
# its own bin/install, and the clone deleted, so no source stays on the
# machine. What an app installs, and the shortcut it binds (in
# ~/.config/hypr/private.lua), are its own; this public repo names none of
# them.
#
#   ./private-apps.sh        install or update every one
set -euo pipefail

topic=omarchy-app

if ! command -v gh >/dev/null || ! gh auth status >/dev/null 2>&1; then
  echo "Skipped: sign in to GitHub first (gh auth login), then run ./private-apps.sh." >&2
  exit 0
fi

owner=$(gh api user --jq .login)
mapfile -t repos < <(gh repo list "$owner" --topic "$topic" --visibility private --limit 100 \
  --json nameWithOwner --jq '.[].nameWithOwner')
if ((${#repos[@]} == 0)); then
  echo "None tagged $topic"
  exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failed=0
for repo in "${repos[@]}"; do
  name=${repo#*/}
  echo "-- $name"
  clone="$work/$name"
  if gh repo clone "$repo" "$clone" -- --quiet --depth 1 && [[ -x $clone/bin/install ]] && "$clone/bin/install"; then
    :
  else
    echo "$name did not install" >&2
    failed=1
  fi
  rm -rf "$clone"
done
exit "$failed"
