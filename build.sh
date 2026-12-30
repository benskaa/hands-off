#!/bin/zsh
# Builds "Hands Off.app" into ./build
set -e
cd "$(dirname "$0")"

# Assemble and sign in a temporary folder: iCloud Drive and other synced folders
# tag bundles with Finder attributes that codesign rejects.
STAGE="$(mktemp -d)"
APP="$STAGE/Hands Off.app"
mkdir -p "$APP/Contents/MacOS"

# Sparkle, the updater: downloaded once, checked against a fixed checksum, kept in .cache.
SPARKLE=2.11.1
SPARKLE_SHA=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
CACHE="$PWD/.cache/sparkle-$SPARKLE"
if [[ ! -d "$CACHE" ]]; then
  curl -fsSL -o "$STAGE/sparkle.tar.xz" "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE/Sparkle-$SPARKLE.tar.xz"
  echo "$SPARKLE_SHA  $STAGE/sparkle.tar.xz" | shasum -a 256 -c - >/dev/null
  mkdir -p "$STAGE/sparkle" .cache
  tar xf "$STAGE/sparkle.tar.xz" -C "$STAGE/sparkle"
  mv "$STAGE/sparkle" "$CACHE"
  rm "$STAGE/sparkle.tar.xz"
fi

# Universal binary, so it runs on both Apple silicon and Intel Macs.
for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -target "$ARCH-apple-macosx13.0" Sources/*.swift -o "$STAGE/HandsOff-$ARCH" \
    -F "$CACHE" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks
done
lipo -create "$STAGE"/HandsOff-* -output "$APP/Contents/MacOS/HandsOff"
rm "$STAGE"/HandsOff-*
cp Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
# Fonts and their licence texts.
cp Fonts/* AppIcon.icns Icon/Assets.car Dots/hand.bin "$APP/Contents/Resources/"
# The light, tape and shadow of the paper, made by Tools/paper.py.
ditto Paper "$APP/Contents/Resources/Paper"
# Small previews. The app downloads the full pictures.
ditto Wallpapers "$APP/Contents/Resources/Wallpapers"
cp "$CACHE/LICENSE" "$APP/Contents/Resources/Sparkle-LICENSE.txt"
mkdir -p "$APP/Contents/Frameworks"
ditto "$CACHE/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
xattr -cr "$APP"

# Sign from the inside out. The XPC services are only for sandboxed apps.
FW="$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$FW/XPCServices" "$FW/Versions/B/XPCServices"
codesign --force --sign - "$FW/Versions/B/Autoupdate" "$FW/Versions/B/Updater.app" "$FW" "$APP"

mkdir -p build
rm -rf "build/Hands Off.app"
mv "$APP" build/
rmdir "$STAGE"

echo "Built build/Hands Off.app"
