#!/bin/sh
# Command Line Tools are enough, no Xcode needed.
cd "$(dirname "$0")" && mkdir -p .build && swiftc -O -swift-version 5 AnkerCore.swift main.swift -o .build/anker-display
