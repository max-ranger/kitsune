#!/usr/bin/env bash
# Installs the .NET SDK into ~/.dotnet with Microsoft's dotnet-install.sh, never through Homebrew,
# whose cask holds one SDK line at a time. dotnet-install.sh skips a version that is already in
# ~/.dotnet, so a second run changes nothing, and another channel installs next to the first. A pkg
# or Homebrew dotnet elsewhere on the machine is left alone: ~/.dotnet goes first on PATH and wins.
#
#   bash bootstrap/scripts/install-dotnet.sh          the latest LTS SDK
#   bash bootstrap/scripts/install-dotnet.sh STS      the latest standard-term SDK
#   bash bootstrap/scripts/install-dotnet.sh 8.0      one line, next to the others
set -euo pipefail

CHANNEL="${1:-LTS}"
INSTALL_DIR="$HOME/.dotnet"
ZSHRC="$HOME/.zshrc"

TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT
curl -fsSL https://dot.net/v1/dotnet-install.sh -o "$TMP"
bash "$TMP" --channel "$CHANNEL" --install-dir "$INSTALL_DIR"

# DOTNET_ROOT names the folder with the dotnet host. It and the global tools go first on PATH.
if grep -qF 'DOTNET_ROOT="$HOME/.dotnet"' "$ZSHRC" 2>/dev/null; then
  :
elif grep -q 'DOTNET_ROOT' "$ZSHRC" 2>/dev/null; then
  echo "$ZSHRC sets DOTNET_ROOT to another folder. Point it at $INSTALL_DIR by hand."
else
  {
    echo ''
    echo '# .NET SDK in ~/.dotnet (kitsune bootstrap/scripts/install-dotnet.sh)'
    echo 'export DOTNET_ROOT="$HOME/.dotnet"'
    echo 'export PATH="$DOTNET_ROOT:$DOTNET_ROOT/tools:$PATH"'
  } >> "$ZSHRC"
  echo "Added DOTNET_ROOT and PATH to $ZSHRC, open a new shell."
fi

echo "SDKs in $INSTALL_DIR:"
"$INSTALL_DIR/dotnet" --list-sdks
