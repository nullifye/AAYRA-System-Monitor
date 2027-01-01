#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
sdk26=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
if [[ -z "${SDKROOT:-}" && -d "$sdk26" && "$(xcode-select -p)" == /Library/Developer/CommandLineTools ]]; then
    export SDKROOT="$sdk26"
fi
bundle="AAYRA Widget.app"
arch="$(uname -m)"
if [[ "${1:-}" == --embedded ]]; then
    bundle="AAYRA.app/Contents/Helpers/$bundle"
    arch=arm64
fi
contents="$bundle/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" .build/widget-cache
swiftc -swift-version 5 -Osize -target "${arch}-apple-macosx15.0" \
    -module-cache-path .build/widget-cache Widget/*.swift Sources/AAYRA/AppSettings.swift \
    Sources/AAYRA/Providers/{CPU,Memory,Disk,GPU,Battery,Network,DiskIO}Provider.swift Sources/AAYRA/Util/{SysctlHelpers,Zstd,AllowanceFormat,Formatters}.swift \
    Sources/AAYRA/Providers/{Agent*,CLIRunner,DeepSeekHarness,OpenCodeContext,PerchContext}.swift -lsqlite3 \
    -o "$contents/MacOS/AAYRAWidget"
cp Resources/AppIcon.icns "$contents/Resources/"
cp Widget/Info.plist "$contents/"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
if [[ "${1:-}" == --open ]]; then open "$bundle"; fi
