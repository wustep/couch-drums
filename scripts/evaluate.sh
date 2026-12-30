#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift test -c release
swift build -c release --product couch-drums-eval
bin="$(swift build -c release --show-bin-path)/couch-drums-eval"
"$bin" synthetic --compare
"$bin" synthetic --challenge --compare
"$bin" fixture "${1:-fixtures/couch-drums.mp4}" --compare --matrix --pose
