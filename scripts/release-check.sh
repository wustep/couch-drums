#!/bin/bash
# Run only after freezing the model, scenes, scoring rules and release floors.
set -euo pipefail
cd "$(dirname "$0")/.."
swift test -c release
swift build -c release --product couch-drums-eval
python3 -m unittest discover -s eval -p 'test_*.py'
shasum -a 256 -c eval/r7/media.sha256
bin=.build/release/couch-drums-eval
out=build/release-check
mkdir -p "$out"
"$bin" scenes synthetic > "$out/synthetic.csv"
"$bin" scenes dev > "$out/dev.csv"
"$bin" scenes sealed > "$out/sealed.csv"
"$bin" fixture "${1:-fixtures/couch-drums.mp4}" --sweep --r7 --split validation > "$out/fixture.csv"
"$bin" fixture "${1:-fixtures/couch-drums.mp4}" --sweep --r7 --split validation --quantum 32 > "$out/fixture-32.csv"
python3 eval/release.py "$out" | tee "$out/gate.txt"
