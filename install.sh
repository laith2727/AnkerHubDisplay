#!/bin/sh
# Builds and installs the CLI (~/.local/bin) and the menu bar app (~/Applications),
# starts the app and registers it as a login item.
set -e
cd "$(dirname "$0")"
core/build.sh
mkdir -p "$HOME/.local/bin"
cp core/.build/anker-display "$HOME/.local/bin/"
pkill -x AnkerHubDisplay || true
macOS-App/build.sh
open "$HOME/Applications/AnkerHubDisplay.app" --args --login
