#!/bin/sh
set -eu

cd "$(dirname "$0")"
xcodebuild -quiet -project RouteLabMac.xcodeproj -scheme RouteLabMac \
    -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath "$PWD/.build/Mac" build

app="$PWD/build/Release/RouteLabMac.app"
archive="$PWD/build/RouteLabMac.zip"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$archive"
printf '%s\n' "$app" "$archive"
