#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
revision=5a44a8bcba68372f696b0a933b928137620bec17
hash=5cfd978b9d63690c2ddcf5d2bafece4a6177d744f5a973a724bff254f4a5b97c
file=.build/geoip.metadb
if [[ ! -f "$file" ]] || ! echo "$hash  $file" | shasum -a 256 -c --status; then
  curl -fsSL --retry 3 "https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/$revision/geoip.metadb" -o "$file"
fi
echo "$hash  $file" | shasum -a 256 -c
