#!/bin/sh

echo "Installing Deno.\n"

curl -fsSL https://deno.land/install.sh | sh

echo "Deno finished installing.\n"

source ~/.zshrc
echo deno --version
