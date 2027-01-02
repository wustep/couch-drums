#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# JOBS=2 keeps the load down, for a laptop on a weak charger.

xcodebuild -project CouchDrums.xcodeproj -scheme CouchDrumsMac \
  -configuration Release -derivedDataPath build/DerivedMac \
  -sdk macosx27.2 -destination 'platform=macOS,arch=arm64' CODE_SIGN_IDENTITY=- ${JOBS:+-jobs $JOBS} build
mkdir -p build/Release
ditto build/DerivedMac/Build/Products/Release/CouchDrums.app build/Release/CouchDrums.app
codesign --verify --strict --deep build/Release/CouchDrums.app

xcodebuild -project CouchDrums.xcodeproj -scheme CouchDrumsIOS \
  -configuration Release -derivedDataPath build/DerivedIOS \
  -sdk iphonesimulator27.2 -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO ${JOBS:+-jobs $JOBS} build
ditto build/DerivedIOS/Build/Products/Release-iphonesimulator/CouchDrumsIOS.app build/Release/CouchDrumsIOS.app
