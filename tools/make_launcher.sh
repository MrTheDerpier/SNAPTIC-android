#!/bin/bash
# Draws the launcher icons from the game's own icon. Usage: make_launcher.sh PROJECT
set -euo pipefail
in="$1/art/textures/anon_icon.png"; out="$1/mobile/launcher"; mkdir -p "$out"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
back="$(convert "$in" -format '%[pixel:p{0,0}]' info:)"
# 25x25 pixels, twelve times as large, with the bottom row stretched to the edge.
convert "$in" -alpha off -filter point -resize 300x300! "$t/big.png"
convert "$t/big.png" -crop 300x1+0+299 +repage -filter point -resize 300x64! "$t/foot.png"
convert -size 432x432 "xc:$back" "$t/big.png" -geometry +66+74 -composite "$t/foot.png" -geometry +66+368 -composite "PNG32:$out/foreground_432.png"
convert -size 432x432 "xc:$back" "PNG32:$out/background_432.png"
# Monochrome: white, the darker the picture the more solid.
convert "$out/foreground_432.png" -alpha off -colorspace Gray -negate -level 14%,55% "$t/mask.png"
convert -size 432x432 xc:white "$t/mask.png" -alpha off -compose CopyOpacity -composite "PNG32:$out/monochrome_432.png"
for s in 192 512; do convert "$in" -filter point -resize ${s}x${s}! "PNG32:$out/icon_$s.png"; done
