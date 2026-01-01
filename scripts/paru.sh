#!/bin/sh

echo "Installing paru (AUR package manager)"

sudo pacman -S --noconfirm --needed base-devel git

cd ~
git clone https://aur.archlinux.org/paru.git

cd paru

makepkg -si

cd ~
