#!/bin/sh
echo "Installing OH-MY-ZSH\n"

sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"

echo "Installing ZSH SYNTAX HIGHLIGHTING\n"

paru -S --noconfirm --needed zsh-syntax-highlighting
echo "source /usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" >>.zshrc

echo "Installing ZSH AUTOSUGGESTIONS"

paru -S --noconfirm --needed zsh-autosuggestions
echo "source /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.plugin.zsh" >>.zshrc

echo "ZSH setup complete.\n"
