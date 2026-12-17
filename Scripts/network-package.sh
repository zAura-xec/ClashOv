#!/bin/bash
# Run as the current user, before macOS Installer requests authorization.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
resources=$(cd "$(dirname "$0")" && pwd -P)
bundle=$(cd "$resources/../.." && pwd -P)
label=com.zaura.clashov.network
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$bundle/Contents/Info.plist")
codesign --verify --deep --strict "$bundle"
root=$(mktemp -d "${TMPDIR:-/tmp}/ClashOv.XXXXXXXX")
trap 'rm -rf "$root"' EXIT
payload="$root/payload"
mkdir -m 755 "$payload"
for file in helper mihomo; do
  install -m 755 "$bundle/Contents/Helpers/$file" "$payload/$file"
done
codesign -dv --verbose=4 "$bundle" 2>&1 | sed -n 's/^CDHash=//p' > "$payload/client.hash"
grep -Eq '^[a-f0-9]{40}$' "$payload/client.hash"
pkgbuild --root "$payload" --scripts "$resources/Installer" --identifier "$label" --version "$version" --ownership recommended --install-location "/Library/PrivilegedHelperTools/$label" "$1"
