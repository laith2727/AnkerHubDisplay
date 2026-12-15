#!/bin/sh
# Self-check of the app logic. No hub, no permissions, nothing is sent.
set -e
cd "$(dirname "$0")"
mkdir -p .build
swiftc -swift-version 5 -parse-as-library ../core/AnkerCore.swift Model.swift Todos.swift Dashboard.swift Weather.swift Power.swift Hotkeys.swift Server.swift System.swift FPS.swift Tests.swift -o .build/tests
.build/tests
