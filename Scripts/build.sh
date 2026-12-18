#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build dist
APP="$PWD/dist/Keyfall.app"
identifier="app.rhinemor.keyfall"
opts=(-O -whole-module-optimization)
if [[ "${1:-}" == "--preview" ]]; then
    identifier="$identifier.preview"
    APP="$PWD/.build/Keyfall Preview.app"
    opts=(-Onone -whole-module-optimization)
elif [[ "${1:-}" == "--debug" ]]; then
    opts=(-Onone -whole-module-optimization)
fi
BUILD="$(mktemp -d "${TMPDIR:-/tmp}/keyfall-build.XXXXXX")"
cleanup_keyfall_build() {
    if [[ -d "$BUILD" && "$(basename "$BUILD")" == keyfall-build.* ]]; then
        /usr/bin/find -P "$BUILD" -depth -delete
    fi
}
trap cleanup_keyfall_build EXIT
BUNDLE="$BUILD/Keyfall.app"
mkdir -p "$BUNDLE/Contents/"{MacOS,Resources}
RES="$BUNDLE/Contents/Resources"
cp Resources/Info.plist "$BUNDLE/Contents/"
if [[ "$identifier" == *.preview ]]; then
    plutil -replace CFBundleIdentifier -string "$identifier" "$BUNDLE/Contents/Info.plist"
    plutil -replace CFBundleName -string 'Keyfall Preview' "$BUNDLE/Contents/Info.plist"
    plutil -replace CFBundleDisplayName -string 'Keyfall Preview' "$BUNDLE/Contents/Info.plist"
    plutil -remove CFBundleDocumentTypes "$BUNDLE/Contents/Info.plist"
fi
plutil -lint "$BUNDLE/Contents/Info.plist"
if [[ ! -e Resources/Banks/GM00.sf2 ]]; then
    echo "Missing embedded bank. See README.md." >&2
    exit 1
fi
if [[ ! -e .build/AppIcon.icns || Scripts/icon.swift -nt .build/AppIcon.icns ]]; then
    mkdir -p "$BUILD/AppIcon.iconset"
    swift Scripts/icon.swift "$BUILD/AppIcon.iconset"
    iconutil -c icns -o .build/AppIcon.icns "$BUILD/AppIcon.iconset"
fi
cp .build/AppIcon.icns Resources/Waterfall.metal Resources/{Glimmer,Nocturne}.mid "$RES/"
mkdir -p "$RES/Banks"
cp Resources/Banks/{GM00,GM00b,GM01,GM02,GM03,GM04,GM05,GM06,GM07,GM08,GM09,GM10,GM11,GM13,GM14,GM16}.sf2 Resources/Banks/MuseScore_General_License.md "$RES/Banks/"
arch="$(uname -m)"
compile_keyfall() {
    swiftc -swift-version 5 -target "$1-apple-macosx14.0" "${opts[@]}" Sources/*.swift -o "$2"
}
if [[ "${1:-}" == "--universal" ]]; then
    compile_keyfall arm64 "$BUILD/Keyfall-arm64"
    compile_keyfall x86_64 "$BUILD/Keyfall-x86_64"
    lipo -create "$BUILD/Keyfall-arm64" "$BUILD/Keyfall-x86_64" -output "$BUNDLE/Contents/MacOS/Keyfall"
    arches="$(lipo -archs "$BUNDLE/Contents/MacOS/Keyfall")"
    [[ "$arches" == *'arm64'* && "$arches" == *'x86_64'* ]]
else
    compile_keyfall "$arch" "$BUNDLE/Contents/MacOS/Keyfall"
fi
xattr -cr "$BUNDLE"
codesign --force --sign - --timestamp=none "$BUNDLE"
codesign --verify --deep --strict --verbose=2 "$BUNDLE"
if [[ -e "$APP" ]]; then
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")" == "$identifier" ]]
    mv "$APP" "$PWD/.build/old-$(basename "$BUILD").app"
fi
mv "$BUNDLE" "$APP"
# Cloud-synced folders can attach FinderInfo once moved. The signed payload
# is validated strictly in staging and again inside the mounted disk image.
codesign --verify --deep --verbose=2 "$APP"
du -sh "$APP"
printf 'Built %s\n' "$APP"
