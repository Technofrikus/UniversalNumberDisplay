#!/bin/sh
# Baut die App und legt sie nach ~/Applications. Mit "test" laufen nur die Tests.
set -e
cd "$(dirname "$0")/../app"
# Außerhalb der Nextcloud bauen
BUILD="$HOME/Library/Developer/Xcode/DerivedData/UniversalNumberDisplay-build"
xcodegen generate --quiet
if [ "$1" = test ]; then
    exec xcodebuild -quiet -scheme UniversalNumberDisplay -derivedDataPath "$BUILD" test
fi
xcodebuild -quiet -scheme UniversalNumberDisplay -configuration Release -derivedDataPath "$BUILD" build
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/UniversalNumberDisplay.app"
cp -R "$BUILD/Build/Products/Release/UniversalNumberDisplay.app" "$HOME/Applications/"
echo "$HOME/Applications/UniversalNumberDisplay.app"
