#!/usr/bin/env bash
# Regenerates Resources/AppIcon.icns and docs/icon.png from the marmot icon in docs/design/ (#130, D-69): the light
# icon from 64 px up, its small version (one whistle bar, no eye) at 16 and 32 px. One icon for every appearance
# until a light and a dark icon can be built (docs/design.md 8.2, 9.1).
set -euo pipefail

cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

iconset="$work/AppIcon.iconset"
mkdir -p "$iconset"
for spec in 16:icon_16x16 32:icon_16x16@2x 32:icon_32x32 64:icon_32x32@2x 128:icon_128x128 \
            256:icon_128x128@2x 256:icon_256x256 512:icon_256x256@2x 512:icon_512x512 1024:icon_512x512@2x; do
  px="${spec%%:*}"
  name="${spec#*:}"
  svg="docs/design/icon-light.svg"
  [ "$px" -le 32 ] && svg="docs/design/icon-small-light.svg"
  swift scripts/make-icon.swift "$svg" "$iconset/$name.png" "$px"
done
iconutil -c icns "$iconset" -o Resources/AppIcon.icns
mkdir -p docs
cp "$iconset/icon_256x256.png" docs/icon.png
echo "Wrote Resources/AppIcon.icns and docs/icon.png"
