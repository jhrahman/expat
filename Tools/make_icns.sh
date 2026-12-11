#!/bin/zsh
# Regenerates Resources/AppIcon.icns from Resources/AppIcon.png (1024x1024)
set -e
cd "$(dirname "$0")/.."
T=$(mktemp -d)
mkdir $T/AppIcon.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/AppIcon.png --out $T/AppIcon.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) Resources/AppIcon.png --out $T/AppIcon.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns $T/AppIcon.iconset -o Resources/AppIcon.icns
