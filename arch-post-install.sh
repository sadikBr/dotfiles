#!/bin/sh

if [ -n "$ZSH_VERSION"]; then
  ./scripts/post-reboot.sh
else
  echo "Installing important programs. This might take a while to complete..."

  echo "This file should be run two times, the first time it will setup paru and zsh and then reboot the system."

  echo "After the system is rebooted run the file for a second time to install the rest of the programs."

  ./scripts/required.sh
fi
