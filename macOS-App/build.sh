#!/bin/sh
# Builds AnkerHubDisplay.app with the Command Line Tools and installs it to ~/Applications.
set -e
cd "$(dirname "$0")"
APP=.build/AnkerHubDisplay.app
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS"
swiftc -O -swift-version 5 -parse-as-library ../core/AnkerCore.swift Model.swift Todos.swift Dashboard.swift Hotkeys.swift Views.swift Server.swift System.swift FPS.swift App.swift -o "$APP/Contents/MacOS/AnkerHubDisplay"
cp Info.plist "$APP/Contents/"
codesign --force --sign - "$APP"
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/AnkerHubDisplay.app"
cp -R "$APP" "$HOME/Applications/"
