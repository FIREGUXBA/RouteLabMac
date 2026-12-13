#!/bin/sh
set -eu

cd "$(dirname "$0")"
xcodebuild -quiet -project RouteLabMac.xcodeproj -scheme RouteLabMac \
    -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath "$PWD/.build/Mac" build

app="$PWD/build/Release/RouteLabMac.app"
archive="$PWD/build/RouteLabMac.zip"
image="$PWD/build/RouteLabMac.dmg"
stage="$PWD/build/dmg"

codesign --verify --deep --strict "$app"

rm -rf "$stage"
mkdir -p "$stage"
ditto "$app" "$stage/RouteLabMac.app"
ln -s /Applications "$stage/Applications"

ditto -c -k --keepParent "$app" "$archive"

rm -f "$image"
hdiutil create -quiet -volname RouteLabMac -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$image"
rm -rf "$stage"

printf '%s\n' "$app" "$archive" "$image"
