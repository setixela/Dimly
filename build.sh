#!/bin/sh
set -eu
cd "$(dirname "$0")"
swift build -c release
app=build/Dimly.app
mkdir -p "$app/Contents/MacOS"
cp .build/release/Dimly "$app/Contents/MacOS/"
cp Info.plist "$app/Contents/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
