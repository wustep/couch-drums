#!/bin/bash
# Use a release binary. Do not start this evaluation until candidates are fixed.
set -euo pipefail
cd "$(dirname "$0")/.."
bin=.build/release/couch-drums-eval
movie="${1:-fixtures/couch-drums.mp4}"
out="${2:-build/r4/results}"
mkdir -p "$out"
"$bin" fixture "$movie" --sweep --split all > "$out/fixture.csv"
"$bin" fixture "$movie" --sweep --split all --quantum 32 > "$out/fixture-32.csv"
"$bin" fixture "$movie" --sweep --split all --camera > "$out/camera.csv"
"$bin" synthetic --sweep > "$out/synthetic.csv"
"$bin" synthetic --challenge --sweep > "$out/irregular.csv"
"$bin" fixture "$movie" --sweep --split heldout --blocks > "$out/blocks.csv"
