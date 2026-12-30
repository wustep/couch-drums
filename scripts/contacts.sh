#!/bin/bash
# Diagnostic contact sheets from unaltered numbered camera frames and the
# corresponding reference display. The pipeline never sees these overlays.
set -euo pipefail
cd "$(dirname "$0")/.."
out=build/r5
mkdir -p "$out"
frames=(2346 2367 2456 2478 2500 3048 3239)
expr=""
for n in "${frames[@]}"; do expr+="between(n\,$((n-4))\,$((n+3)))+"; done
ffmpeg -nostdin -v error -i "${1:-fixtures/couch-drums.mp4}" -an -vf "select=${expr%+}" -fps_mode passthrough -start_number 0 -y "$out/p-%d.png"
for i in "${!frames[@]}"; do
    n=${frames[$i]}
    base=$((i*8))
    tiles=()
    for k in 0 2 3 4 5 7; do
        frame=$((n+k-4))
        tile="$out/c-$frame.jpg"
        magick "$out/p-$((base+k)).png" -crop 980x650+190+0 +repage -resize 490x325 \
            -background '#151819' -gravity North -splice 0x30 -font /System/Library/Fonts/Helvetica.ttc \
            -fill white -pointsize 18 -annotate +0+3 "$frame    ($((k-4)) frames)" -quality 94 "$tile"
        tiles+=("$tile")
    done
    title=$(awk -F, -v n="$n" '$1==n{print "Frame " n "     Map   " $2 "     |     R4   " $3 "     |     Available camera frame   " $5}' "$out/audit.csv")
    magick montage -font /System/Library/Fonts/Helvetica.ttc "${tiles[@]}" -tile 3x2 -geometry +2+2 -background '#151819' "$out/grid-$n.jpg"
    magick "$out/grid-$n.jpg" -background '#151819' -gravity North -splice 0x38 -font /System/Library/Fonts/Helvetica.ttc \
        -pointsize 22 -fill '#91e7d2' -annotate +0+5 "$title" "$out/contact-$n.jpg"
    magick "$out/p-$((base+4)).png" -resize 1280x720 "$out/map-$n.jpg"
done
