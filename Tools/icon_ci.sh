#!/bin/zsh
# Renders AppIcon.icon in every macOS look and compiles it to Assets.car. Needs Xcode 26 or newer.
# Usage: zsh Tools/icon_ci.sh <output-folder>
cd "$(dirname "$0")/.."
OUT="$1"; mkdir -p "$OUT/looks" "$OUT/compiled"
FAILED=0
{
  sw_vers; ls -d /Applications/Xcode*.app
  # The newest Xcode on the machine.
  export DEVELOPER_DIR="$(ls -d /Applications/Xcode*.app | sort -V | tail -1)/Contents/Developer"
  xcodebuild -version
  ICTOOL="$(find -L "$DEVELOPER_DIR/../Applications/Icon Composer.app" -name ictool -type f | head -1)"
  echo "ictool: $ICTOOL"
  "$ICTOOL" --help
  "$ICTOOL" --version

  look() { # name rendition size [extra options]
    echo "--- $1"
    "$ICTOOL" AppIcon.icon --export-image --output-file "$OUT/looks/$1.png" --platform macOS --rendition $2 --width $3 --height $3 --scale 1 "${@:4}" || FAILED=1
  }
  for R in Default Dark ClearLight ClearDark TintedLight TintedDark; do look $R $R 1024; done
  for R in TintedLight TintedDark; do
    look $R-pink $R 1024 --tint-color 0.95 --tint-strength 0.8
    look $R-blue $R 1024 --tint-color 0.6 --tint-strength 0.8
  done
  for S in 32 64; do look Default-$S Default $S; look TintedDark-$S TintedDark $S; done

  echo "--- actool"
  xcrun actool AppIcon.icon --compile "$OUT/compiled" --app-icon AppIcon --platform macosx --target-device mac \
    --minimum-deployment-target 13.0 --output-partial-info-plist "$OUT/compiled/partial.plist" \
    --output-format human-readable-text --notices --warnings --errors || FAILED=1
  [[ -f "$OUT/compiled/Assets.car" ]] || FAILED=1
  ls -lR "$OUT"; cat "$OUT/compiled/partial.plist"
  xcrun assetutil --info "$OUT/compiled/Assets.car"
} > "$OUT/log.txt" 2>&1
cat "$OUT/log.txt"
exit $FAILED
