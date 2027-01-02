#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=build/DerivedMac/Build/Products/Release
modules=build/DerivedMac/Build/Intermediates.noindex/GeneratedModuleMaps
mkdir -p build/screenshots
ffmpeg -hide_banner -loglevel error -nostdin -i fixtures/couch-drums.mp4 -an \
    -vf "select=eq(n\,971),crop=1192:660:0:0" -frames:v 1 -y build/screenshots/camera.png
swiftc -parse-as-library -D RENDER_SNAPSHOTS -module-cache-path build/swiftcache \
    -I "$out" -Xcc -fmodule-map-file="$modules"/DrumDSP.modulemap \
    Apps/{CouchDrumsApp,Stage,Settings,Studio,PadInput,BeatStrip,CheckResults,PadLoop,SetupCoach,FastCheckCard,SheetParts,SetupsSheet,SoundSheet}.swift scripts/{Render,PhoneText}.swift \
    "$out"/CouchDrumsCore.o "$out"/DrumDSP.o -framework AudioToolbox -framework AVFAudio \
    -o build/render
build/render "$@"
