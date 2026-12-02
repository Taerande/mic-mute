#!/bin/bash
# Build MicMute.app with swiftc (no Xcode GUI), run smoke tests, ad-hoc sign, optionally install.
# Usage: ./build.sh [--install]
set -euo pipefail
cd "$(dirname "$0")"
BUILD=build
APP=$BUILD/MicMute.app
rm -rf "$BUILD"; mkdir -p "$BUILD"

echo "== tests"
swiftc -swift-version 5 -O Sources/Core.swift Tests/main.swift -o "$BUILD/core-tests"
"$BUILD/core-tests"

echo "== build"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -swift-version 5 -O -target "$(uname -m)-apple-macos13.0" \
  -framework AppKit -framework CoreAudio -framework AudioToolbox -framework Carbon \
  Sources/*.swift -o "$APP/Contents/MacOS/MicMute"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --deep --sign - "$APP"
codesign --verify --verbose "$APP"

if [[ "${1:-}" == "--install" ]]; then
  echo "== install"
  osascript -e 'quit app id "com.taerande.micmute"' 2>/dev/null || true
  pkill -x MicMute 2>/dev/null || true
  sleep 1
  rm -rf /Applications/MicMute.app
  cp -R "$APP" /Applications/MicMute.app
  open /Applications/MicMute.app
fi
