#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tools=.build/sparkle-tools
if [[ ! -x "$tools/bin/generate_appcast" ]]; then
    mkdir -p "$tools"
    curl -fsSL https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-2.10.1.tar.xz -o "$tools/dist.tar.xz"
    echo "1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27  $tools/dist.tar.xz" | shasum -a 256 -c -
    tar xf "$tools/dist.tar.xz" -C "$tools" bin
fi

stage=$(mktemp -d "$PWD/build/update.XXXXXX")
trap 'rm -rf "$stage"' EXIT
cp build/RouteLabMac.zip "$stage/"
ditto -x -k "$stage/RouteLabMac.zip" "$stage/unpacked"
app="$stage/unpacked/RouteLabMac.app"
codesign --verify --deep --strict "$app"
info="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$info")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
build=$(plutil -extract CFBundleVersion raw "$info")
[[ "$build" == "$version" || ( "${build%.*}" == "$version" && "${build##*.}" =~ ^[0-9]+$ ) ]]
test "$(plutil -extract SUPublicEDKey raw "$info")" = "$(plutil -extract SUPublicEDKey raw Updates.plist)"
if [[ $# -gt 0 ]]; then cp "$1" "$stage/RouteLabMac.md"; fi
args=(--maximum-deltas 0 --embed-release-notes --download-url-prefix "https://github.com/FIREGUXBA/RouteLabMac/releases/download/v$version/")
if [[ -n "${SPARKLE_PRIVATE_KEY:-}" ]]; then
    printf '%s' "$SPARKLE_PRIVATE_KEY" | env -u SPARKLE_PRIVATE_KEY "$tools/bin/generate_appcast" --ed-key-file - "${args[@]}" "$stage"
else
    "$tools/bin/generate_appcast" --account com.routelab.mac "${args[@]}" "$stage"
fi
xcrun swift scripts/verify_update.swift "$stage/appcast.xml" "$stage/RouteLabMac.zip" "$version"
mv "$stage/appcast.xml" build/appcast.xml
