#!/bin/bash
# Look for memory, undefined-behavior and threading bugs in the audio engine.
# Three threads use it at once, as in the app. Silent: no device is opened.
set -euo pipefail
cd "$(dirname "$0")/.."
src=Sources/DrumDSP
out=build/check-engine
mkdir -p "$out"
for checker in address,undefined thread; do
    name=${checker%%,*}
    clang -Wall -Werror -O1 -g -fno-omit-frame-pointer -fsanitize="$checker" -fno-sanitize-recover=all \
        -I"$src/include" "$src/Engine.c" "$src/Detector.c" eval/engine_threads.c -o "$out/$name"
    # seed, sample rate, samples per block. Each run covers at least 60 seconds of playing.
    for run in "1 48000 64" "2 48000 32" "3 44100 100" "4 96000 128" "5 192000 441" "6 48000 512"; do
        read -r seed rate block <<<"$run"
        echo "$checker · $rate Hz · $block samples"
        TSAN_OPTIONS=halt_on_error=1 "$out/$name" $((rate * 60 / block + 1)) "$seed" "$rate" "$block"
    done
done
echo "No problems found."
