#!/bin/sh

echo "Installing zsh and using it as the default shell.\n"

paru -S --noconfirm --needed zsh

chsh -s $(which zsh)

echo "Zsh has been installed and set as the default shell. The system should be rebooted for the changes to take effect.\n"
echo "The system will reboot after 20 seconds."

(sleep 20 && sudo reboot) &
