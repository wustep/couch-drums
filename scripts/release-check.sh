#!/bin/bash
# Run on the release candidate. Development and test scoring stay separate.
set -euo pipefail
cd "$(dirname "$0")/.."
swift test -c release
swift build -c release --product couch-drums-eval
bin=.build/release/couch-drums-eval
out=build/release-check
mkdir -p "$out"
"$bin" fixture "${1:-fixtures/couch-drums.mp4}" --sweep --r6 --split validation > "$out/fixture.csv"
"$bin" synthetic --sweep --r6 > "$out/regular.csv"
"$bin" synthetic --challenge --sweep --r6 > "$out/challenge.csv"
"$bin" fixture "${1:-fixtures/couch-drums.mp4}" --sweep --r6 --split validation --quantum 32 > "$out/fixture-32.csv"
python3 eval/release.py "$out"
