#!/usr/bin/env bash
# Regenerates Resources/AppIcon.icns and docs/icon.png from scripts/make-icon.swift.
set -euo pipefail

cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

swift scripts/make-icon.swift "$work/icon_1024.png"

iconset="$work/AppIcon.iconset"
mkdir -p "$iconset"
for spec in 16:icon_16x16 32:icon_16x16@2x 32:icon_32x32 64:icon_32x32@2x 128:icon_128x128 \
            256:icon_128x128@2x 256:icon_256x256 512:icon_256x256@2x 512:icon_512x512 1024:icon_512x512@2x; do
  px="${spec%%:*}"
  name="${spec#*:}"
  sips -z "$px" "$px" "$work/icon_1024.png" --out "$iconset/$name.png" >/dev/null
done
iconutil -c icns "$iconset" -o Resources/AppIcon.icns
mkdir -p docs
cp "$iconset/icon_256x256.png" docs/icon.png
echo "Wrote Resources/AppIcon.icns and docs/icon.png"
