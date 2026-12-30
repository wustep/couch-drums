#!/bin/bash
# Run on the release candidate. Development and test scoring stay separate.
set -euo pipefail
cd "$(dirname "$0")/.."
swift test -c release
swift build -c release --product couch-drums-eval
bin=.build/release/couch-drums-eval
out=build/release-check
mkdir -p "$out"
"$bin" fixture "${1:-fixtures/couch-drums.mp4}" --sweep --r5 --split heldout > "$out/fixture.csv"
"$bin" synthetic --sweep --r5 > "$out/regular.csv"
"$bin" synthetic --challenge --sweep --r5 > "$out/challenge.csv"
python3 eval/release.py "$out"
