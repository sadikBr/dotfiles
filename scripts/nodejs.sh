#!/bin/sh

echo "Installing NodeJS environment."

echo "Installing NVM (Node Version Manager)."

curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash

echo "Installing the lts version of NodeJS."

source ~/.zshrc
nvm install --lts

echo "NodeJS has been installed."

source ~/.zshrc
echo node --version
echo npm --version
