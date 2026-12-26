#!/bin/zsh
# Builds "Hands Off.app" into ./build
set -e
cd "$(dirname "$0")"

# Assemble and sign in a temporary folder: iCloud Drive and other synced folders
# tag bundles with Finder attributes that codesign rejects.
STAGE="$(mktemp -d)"
APP="$STAGE/Hands Off.app"
mkdir -p "$APP/Contents/MacOS"

# Universal binary, so it runs on both Apple silicon and Intel Macs.
for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -target "$ARCH-apple-macosx13.0" Sources/main.swift -o "$STAGE/HandsOff-$ARCH"
done
lipo -create "$STAGE"/HandsOff-* -output "$APP/Contents/MacOS/HandsOff"
rm "$STAGE"/HandsOff-*
cp Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
# Fonts and their licence texts.
cp Fonts/* AppIcon.icns "$APP/Contents/Resources/"
xattr -cr "$APP"
codesign --force --sign - "$APP"

mkdir -p build
rm -rf "build/Hands Off.app"
mv "$APP" build/
rmdir "$STAGE"

echo "Built build/Hands Off.app"
