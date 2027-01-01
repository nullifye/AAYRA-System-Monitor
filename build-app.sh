#!/bin/bash
# Builds AAYRA.app from the Swift package. Usage: ./build-app.sh [--open]
set -euo pipefail
cd "$(dirname "$0")"

# Standalone Command Line Tools can ship the macOS 27 SDK without
# SwiftUIMacros, which that SDK needs for @State. Respect explicit SDKs.
sdk26=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
if [[ -z "${SDKROOT:-}" && -d "$sdk26" &&
      "$(xcode-select -p)" == /Library/Developer/CommandLineTools &&
      "$(xcrun --show-sdk-version)" == 27.* ]]; then
    export SDKROOT="$sdk26"
    echo "Using $SDKROOT for SwiftUI compatibility"
fi

swift build -c release --arch arm64 -Xswiftc -Osize

APP="AAYRA.app"
BIN="$(swift build -c release --arch arm64 --show-bin-path)/AAYRA"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AAYRA"
strip -x "$APP/Contents/MacOS/AAYRA"     # drop debug symbols (roughly halves the binary)
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/AgentContextModels.deflate "$APP/Contents/Resources/AgentContextModels.deflate"
cp Resources/AgentIcons/*.png "$APP/Contents/Resources/"
cp Resources/AgentIcons/LICENSE "$APP/Contents/Resources/AgentIcons-LICENSE"
cp Resources/AgentIcons/NOTICE.md "$APP/Contents/Resources/AgentIcons-NOTICE.md"
./build-widget.sh --embedded
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"

echo "Built $(pwd)/$APP"
if [[ "${1:-}" == "--open" ]]; then
    pkill -x AAYRA 2>/dev/null || true
    open "$APP"
fi
