#!/bin/sh
# Undoes install.sh: hub image, login item, app, CLI, settings, own to-dos and Claude Code hooks.
# Calendars, reminders and other images on the hub are not touched.
cd "$(dirname "$0")"
app="$HOME/Applications/AnkerHubDisplay.app"
pkill -x AnkerHubDisplay
security delete-keychain "$HOME/Library/Keychains/AnkerHubDisplay-signing.keychain-db" 2>/dev/null
[ -x "$app/Contents/MacOS/AnkerHubDisplay" ] && "$app/Contents/MacOS/AnkerHubDisplay" --unregister
"$HOME/.local/bin/anker-display" reset || echo "hub not reachable: our image stays on it"
python3 scripts/remove-hooks.py
defaults delete io.github.ankerhubdisplay 2>/dev/null
rm -rf "$app" "$HOME/.local/bin/anker-display" "$HOME/Library/Application Support/AnkerHubDisplay"
echo "done. Permissions (calendar, screen recording) can be removed in System Settings."
