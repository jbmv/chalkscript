#!/bin/sh
# Generates the Xcode project of ChalkScript Try with XcodeGen, from a clean checkout, and then:
#
#   TryApp/build.sh            builds the app for the iPad simulator into TryApp/build.noindex and prints
#                              its path; nothing is signed.
#   TryApp/build.sh open       opens the project in Xcode, from which the app is run on an iPad.
set -eu
cd "$(dirname "$0")"
command -v xcodegen >/dev/null || { echo "build.sh: xcodegen is needed (brew install xcodegen)" >&2; exit 69; }
xcodegen generate --quiet
if [ "${1:-}" = "open" ]; then
    open ChalkScriptTry.xcodeproj
    exit 0
fi
xcodebuild -project ChalkScriptTry.xcodeproj -scheme ChalkScriptTry -configuration Debug \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath build.noindex/DerivedData \
    CODE_SIGNING_ALLOWED=NO -quiet build
echo "$PWD/build.noindex/DerivedData/Build/Products/Debug-iphonesimulator/ChalkScript Try.app"
