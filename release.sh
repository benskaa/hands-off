#!/bin/zsh
# Publishes a new version: ./release.sh 1.2
# Write the "## 1.2" section in CHANGELOG.md first. Everything else is done here: version number,
# build, signature, commit, GitHub release and the update feed that installed copies read.
# The signing key is the Keychain item "sparkle-hands-off". Without it, no update is accepted.
set -e
cd "$(dirname "$0")"
VERSION="$1"
[[ "$VERSION" =~ '^[0-9]+(\.[0-9]+)+$' ]] || { echo "usage: ./release.sh 1.2"; exit 1; }
grep -qxF "## $VERSION" CHANGELOG.md || { echo "Write a \"## $VERSION\" section in CHANGELOG.md first."; exit 1; }
[[ "$(git branch --show-current)" == main ]] || { echo "Switch to main first."; exit 1; }
security find-generic-password -s sparkle-hands-off >/dev/null 2>&1 || { echo "The signing key is not in this Mac's Keychain."; exit 1; }
git fetch -q --tags
[[ -z "$(git tag -l "v$VERSION")" ]] || { echo "v$VERSION is already released."; exit 1; }
[[ -z "$(git log HEAD..origin/main --oneline)" ]] || { echo "Pull first."; exit 1; }

# Sparkle compares CFBundleVersion, so it must go up every time.
plist() { /usr/libexec/PlistBuddy -c "$1" Info.plist }
if [[ "$(plist 'Print :CFBundleShortVersionString')" != "$VERSION" ]]; then
  plist "Set :CFBundleShortVersionString $VERSION"
  plist "Set :CFBundleVersion $(($(plist 'Print :CFBundleVersion') + 1))"
fi

./build.sh
DMG=build/Hands-Off.dmg   # for people; the updater and Homebrew use the zip
Tools/dmg/make.sh "build/Hands Off.app" "$DMG"
ZIP=build/Hands-Off.zip
rm -f "$ZIP"
ditto -c -k --keepParent "build/Hands Off.app" "$ZIP"

SIGN=(.cache/sparkle-*/bin/sign_update)
key() { security find-generic-password -s sparkle-hands-off -w }
SIGNATURE="$(key | "$SIGN[-1]" --ed-key-file - -p "$ZIP")"
key | "$SIGN[-1]" --ed-key-file - --verify "$ZIP" "$SIGNATURE"
python3 Tools/appcast.py "$ZIP" "$SIGNATURE" "https://github.com/benskaa/hands-off/releases/download/v$VERSION/Hands-Off.zip" > build/appcast.xml

git add -A
git diff --cached --quiet || git commit -m "Hands Off $VERSION"
git push
awk -v h="## $VERSION" '$0 == h { on = 1; next } /^## / { on = 0 } on' CHANGELOG.md > build/notes.md
gh release create "v$VERSION" "$DMG" "$ZIP" --target "$(git rev-parse HEAD)" --title "Hands Off $VERSION" --notes-file build/notes.md

# Last, so that no installed copy hears about a version it cannot download yet.
cp build/appcast.xml docs/appcast.xml
git add docs/appcast.xml
git commit -m "Update feed: $VERSION"
git push
# The Homebrew tap, if it is next to this repo.
TAP=../homebrew-tap
if [[ -f $TAP/Casks/hands-off.rb ]]; then
  SHA="$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
  sed -i '' -e "s/^  version \".*\"/  version \"$VERSION\"/" -e "s/^  sha256 \".*\"/  sha256 \"$SHA\"/" $TAP/Casks/hands-off.rb
  git -C $TAP add -A
  git -C $TAP commit -qm "Hands Off $VERSION" && git -C $TAP push -q || echo "The tap was not updated. Do it by hand."
fi
echo "Released $VERSION. Installed copies get it within a day."
