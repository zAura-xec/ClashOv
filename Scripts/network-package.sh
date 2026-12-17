#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bundle="${1:-dist/ClashOv.app}"
label=com.zaura.clashov.network
root=$(mktemp -d "$PWD/.build/network.XXXXXXXX")
trap 'rm -rf "$root"' EXIT
payload="$root"
mkdir -p "$payload"
chmod 755 "$root"
swiftc -O -target "$(uname -m)-apple-macos14.0" -DNETWORK_SERVICE Sources/ClashOv/{NetworkProtocol,SystemProxy}.swift Helper/main.swift -o "$payload/helper"
codesign --force --options runtime --sign - "$payload/helper"
install -m 755 "$bundle/Contents/Helpers/mihomo" "$payload/mihomo"
codesign -dv --verbose=4 "$bundle" 2>&1 | sed -n 's/^CDHash=//p' > "$payload/client.hash"
grep -Eq '^[a-f0-9]{40}$' "$payload/client.hash"
pkgbuild --root "$root" --scripts Helper/Installer --identifier "$label" --version 0.2.5 --ownership recommended --install-location "/Library/PrivilegedHelperTools/$label" "$(dirname "$bundle")/ClashOv-Network.pkg"
