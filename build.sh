#!/bin/sh
set -eu
cd "$(dirname "$0")"
swift build -c release
app=build/Dimly.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks"
cp .build/release/Dimly "$app/Contents/MacOS/"
cp Info.plist "$app/Contents/"
# Embed Sparkle with its symlinks and nested helpers intact. The binary finds it through
# the @executable_path/../Frameworks rpath set in Package.swift.
rm -rf "$app/Contents/Frameworks/Sparkle.framework"
ditto .build/release/Sparkle.framework "$app/Contents/Frameworks/Sparkle.framework"
otool -l "$app/Contents/MacOS/Dimly" | grep -q "@executable_path/../Frameworks"
# Local ad hoc signature. Sparkle's nested helpers keep their upstream signatures.
codesign --force --sign - "$app"
codesign --verify --strict --deep "$app"
