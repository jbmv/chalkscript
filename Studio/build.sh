#!/bin/sh
# Builds ChalkScript Studio from a clean checkout: generates the Xcode project with XcodeGen,
# builds the app with xcodebuild into Studio/build.noindex, and builds the desktop extension for
# Claude's desktop app from the app's helper. Prints the paths of the app and the extension. The
# folder's name ends in .noindex so that Spotlight does not offer this build beside the installed app.
#
# Usage: Studio/build.sh [Debug|Release]   (default: Debug)
set -eu
cd "$(dirname "$0")"
configuration="${1:-Debug}"
command -v xcodegen >/dev/null || { echo "build.sh: xcodegen is needed (brew install xcodegen)" >&2; exit 69; }
xcodegen generate --quiet
xcodebuild -project ChalkScriptStudio.xcodeproj -scheme ChalkScriptStudio -configuration "$configuration" \
    -derivedDataPath build.noindex/DerivedData -quiet build
app="$PWD/build.noindex/DerivedData/Build/Products/$configuration/ChalkScript Studio.app"
# The bundle's own date is the day it was first made; set it to now, so Finder shows when it was built.
touch "$app"
echo "$app"
Extension/build-extension.sh "$app"
