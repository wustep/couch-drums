#!/bin/bash
# Run only after freezing the model, scenes, scoring rules and release floors.
set -euo pipefail
cd "$(dirname "$0")/.."
swift test -c release
swift build -c release --product couch-drums-eval
python3 -m unittest discover -s eval -p 'test_*.py'
shasum -a 256 -c eval/r7/media.sha256
shasum -a 256 -c eval/r8/media.sha256
out=build/release-check
mkdir -p "$out"
python3 eval/round8.py "$out" --fixture "${1:-fixtures/couch-drums.mp4}"
python3 eval/release.py "$out" --round8 | tee "$out/gate.txt"
