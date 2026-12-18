#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/Keyfall.app"
test -x "$app/Contents/MacOS/Keyfall"
identifier=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")
[[ "$identifier" == "app.rhinemor.keyfall" ]]
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
arch=$(lipo -archs "$app/Contents/MacOS/Keyfall")
if [[ "$arch" == *" "* ]]; then arch=universal; fi
name="Keyfall-$version-$arch.dmg"
stage="$(mktemp -d "$TMPDIR/keyfall-package.XXXXXX")"
sourceDir="$stage/image"
mountDir="$stage/mount"
mkdir -p "$sourceDir" "$mountDir"
attached=0
cleanup_keyfall_image() {
    if [[ "$attached" == 1 ]]; then
        hdiutil detach "$mountDir" -quiet || return
    fi
    if [[ "$stage" == "$TMPDIR"/keyfall-package.* && -d "$stage" ]]; then
        /usr/bin/find "$stage" -depth -delete
    fi
}
trap cleanup_keyfall_image EXIT

ditto --noextattr --norsrc "$app" "$sourceDir/Keyfall.app"
xattr -cr "$sourceDir/Keyfall.app"
codesign --verify --deep --strict --verbose=2 "$sourceDir/Keyfall.app"
ln -s /Applications "$sourceDir/Applications"

# No Logic resources, test files, or build tools may be shipped.
if find "$sourceDir/Keyfall.app" -type f \( -iname '*.exs' -o -iname '*.caf' -o -iname '*.aif*' -o -iname '*.wav' -o -iname '*.logicx' \) | grep -q .; then
    echo "Unexpected instrument or audio file." >&2; exit 1
fi
[[ "$(find "$sourceDir/Keyfall.app/Contents/Resources/Banks" -name '*.sf2' | wc -l | tr -d ' ')" == 16 ]]
test -s "$sourceDir/Keyfall.app/Contents/Resources/Banks/MuseScore_General_License.md"
hdiutil create -quiet -volname Keyfall -fs HFS+ -srcfolder "$sourceDir" -format UDZO -imagekey zlib-level=8 "$stage/$name"
hdiutil verify -quiet "$stage/$name"
hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$mountDir" "$stage/$name" -quiet
attached=1
codesign --verify --deep --strict --verbose=2 "$mountDir/Keyfall.app"
diff -qr "$app/Contents" "$mountDir/Keyfall.app/Contents"
[[ "$(readlink "$mountDir/Applications")" == /Applications ]]
echo "Image verified and mounted. Comparing resources and checking playback."
KEYFALL_RESOURCES="$mountDir/Keyfall.app/Contents/Resources" ./Scripts/test.sh "$@"
hdiutil detach "$mountDir" -quiet
attached=0
if [[ -f "$PWD/dist/$name" ]]; then mv "$PWD/dist/$name" "$PWD/.build/old-$(basename "$stage")-$name"; fi
mv "$stage/$name" "$PWD/dist/"
cd dist
shasum -a 256 "$name" > "$name.sha256"
du -h "$name"
echo "Verified $PWD/$name"
