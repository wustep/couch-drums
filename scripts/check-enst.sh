#!/bin/bash
# Original unit data only. A pair of synthetic clicks, a simultaneous marker,
# and an independent blank video exercise both FFmpeg paths including spaces.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
dir=$(mktemp -d "build/ENST unit.XXXXXX")
printf '0.250000\tbd\r\n0.250000 chh\r\n0.750000\trc3\r\n' > "$dir/take.txt"
ffmpeg -nostdin -loglevel error -f lavfi -i "aevalsrc=0.5*(eq(n\\,12000)+eq(n\\,36000)):s=48000:d=1" "$dir/take.wav"
ffmpeg -nostdin -loglevel error -f lavfi -i "color=black:size=32x32:rate=25:duration=1" -c:v mpeg4 "$dir/angle 2.avi"
result=$(.build/release/couch-drums-eval enst "$dir/take.wav" "$dir/take.txt" --video "$dir/angle 2.avi")
echo "$result"
grep -q 'Decoded first video frame' <<<"$result"
grep -q '3 events · 2 distinct times · bd, chh, rc3' <<<"$result"
grep -q '2 predictions, 2/3 matches' <<<"$result"
