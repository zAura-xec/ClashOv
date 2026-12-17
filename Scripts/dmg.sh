#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Scripts/Info.plist)
mkdir -p dist
stage=$(mktemp -d "$PWD/dist/.stage.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
folder="$stage/ClashOv"
mkdir "$folder"
CLASHOV_OUTPUT="$folder/ClashOv.app" Scripts/build.sh
ln -s /Applications "$stage/Applications"
image="dist/ClashOv-$version-$(uname -m).dmg"
hdiutil create -srcfolder "$stage" -volname "ClashOv $version" -format UDZO -fs HFS+ -ov "$image"
hdiutil verify "$image"
shasum -a 256 "$image" > "$image.sha256"
