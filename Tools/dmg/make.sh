#!/bin/zsh
# Makes the disk image that people download: Tools/dmg/make.sh "build/Hands Off.app" build/Hands-Off.dmg
# The first time, it installs dmgbuild in .cache (needs the internet).
set -e
APP="${1:A}"; DMG="${2:A}"
cd "${0:A:h}/../.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

swiftc Tools/dmg/picture.swift -o "$WORK/picture"
"$WORK/picture" . "$WORK/1x.png" 1
"$WORK/picture" . "$WORK/2x.png" 2
# One file with both sizes, so that it is sharp on every display.
# (-cat, not -cathidpicheck: that one marks the large picture as 1320 points wide.)
for N in 1 2; do sips -s format tiff "$WORK/${N}x.png" --out "$WORK/${N}x.tiff" >/dev/null; done
tiffutil -cat "$WORK/1x.tiff" "$WORK/2x.tiff" -out "$WORK/background.tiff" 2>/dev/null

VENV=.cache/dmgbuild-1.6.5
if [[ ! -x $VENV/bin/dmgbuild ]]; then
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install --quiet --disable-pip-version-check dmgbuild==1.6.5
fi
rm -f "$DMG"
"$VENV/bin/dmgbuild" -s Tools/dmg/settings.py -D app="$APP" -D icon=AppIcon.icns -D picture="$WORK/background.tiff" "Hands Off" "$DMG" >/dev/null

# Look inside: the app must still have a valid signature after the copy.
mkdir "$WORK/look"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$WORK/look" "$DMG"
codesign --verify --deep --strict "$WORK/look/Hands Off.app" && OK=1 || OK=
hdiutil detach -quiet "$WORK/look"
[[ -n $OK ]] || { echo "The app in the disk image has no valid signature."; exit 1; }
echo "Built $DMG"
