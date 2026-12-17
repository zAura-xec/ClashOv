#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case $(uname -m) in
arm64) arch=arm64; hash=82964a173f0c8741e22cf361dd9b78da1e8840c02ec0a1af6b5aa849a684aed7;;
x86_64) arch=amd64-compatible; hash=59d6ff6d2e9d38ea5716e430edb400c3492eafb4e9e3eda6b3d933dd5f6f6147;;
esac
mkdir -p .build
file=.build/mihomo-$arch-v1.19.35.gz
if [[ ! -f "$file" ]] || ! echo "$hash  $file" | shasum -a 256 -c --status; then
 curl -fLSs --retry 3 "https://github.com/MetaCubeX/mihomo/releases/download/v1.19.35/mihomo-darwin-$arch-v1.19.35.gz" -o "$file"
fi
echo "$hash  $file" | shasum -a 256 -c
gzip -dc "$file" > .build/mihomo.new
chmod 755 .build/mihomo.new
mv .build/mihomo.new .build/mihomo
.build/mihomo -v
