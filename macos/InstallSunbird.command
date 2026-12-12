#!/bin/bash
set -eu
file="$(mktemp)"
trap 'rm -f "$file"' EXIT
echo 'Downloading the official Sunbird installer…'
curl --proto '=https' -fsSL https://raw.githubusercontent.com/sunbird-tools/sunbird/f5d3c13b336d0e002cf5079dc3b22d51c22dd738/scripts/install-discord.sh -o "$file"
echo "5150dfc130cfed5d56e9b684576c371d6662eb58f5d05c96e6a49fbcc9b652e2  $file" | shasum -a 256 -c -
/bin/sh "$file"
