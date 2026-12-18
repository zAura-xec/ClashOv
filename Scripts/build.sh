#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
Scripts/core.sh
Scripts/geoip.sh
swift build -c release
bin="$(swift build -c release --show-bin-path)"
bundle="${CLASHOV_OUTPUT:-dist/ClashOv.app}"
app="$bundle/Contents"
mkdir -p "$app"/{MacOS,Helpers,Resources}
swift Scripts/Icon.swift
iconutil -c icns .build/ClashOv.iconset -o "$app/Resources/ClashOv.icns"
cp Scripts/Info.plist "$app/"
cp Scripts/Mihomo-LICENSE "$app/Resources/"
install -m 644 .build/geoip.metadb "$app/Resources/geoip.metadb"
install -m 644 .build/checkouts/Yams/LICENSE "$app/Resources/Yams-LICENSE"
install -m 755 "$bin/ClashOv" "$app/MacOS/ClashOv"
install -m 755 .build/mihomo "$app/Helpers/mihomo"
codesign --force --options runtime --sign - "$app/Helpers/mihomo"
xcrun clang -O2 -Wall -Wextra -mmacosx-version-min=14.0 Helper/CoreHost.c -o "$app/Helpers/CoreHost"
codesign --force --options runtime --sign - "$app/Helpers/CoreHost"
swiftc -O -target "$(uname -m)-apple-macos14.0" -DNETWORK_SERVICE Sources/ClashOv/{NetworkProtocol,SystemProxy}.swift Helper/main.swift -o "$app/Helpers/helper"
codesign --force --options runtime --sign - "$app/Helpers/helper"
mkdir -p "$app/Resources/Installer"
install -m 755 Helper/Installer/{preinstall,postinstall} "$app/Resources/Installer/"
install -m 644 Scripts/network-package.sh "$app/Resources/network-package.sh"
codesign --force --options runtime --sign - "$bundle"
codesign --verify --deep --strict "$bundle"
