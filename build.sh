#!/bin/bash
# Builds build/Thanh.app for this Mac, signed with your Apple Development certificate. macOS ties the
# Accessibility permission to the signature: with another one the user has to allow the app again.
# With several certificates, choose one with CODESIGN_IDENTITY_SHA=<SHA-1>.
set -euo pipefail
cd "$(dirname "$0")"

BUILD=$(cat VERSION 2> /dev/null || echo $((167 + $(git rev-list --count HEAD))))   # release.sh writes the file, for the public repository
VERSION=0.1.$BUILD
ID=dev.hoangtrung.thanh   # the windows are $ID.ui, which Core.swift relies on

IDENTITY="${CODESIGN_IDENTITY_SHA:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}"
[ -n "$IDENTITY" ] || { echo "No Apple Development certificate found" >&2; exit 1; }

engine/build.sh
(cd core && swift build -c release --product Thanh && swift build -c release --product thanh-ui)

# Put together aside, so that a failure leaves the last good app alone.
rm -rf build/new
APP=build/new/Thanh.app

bundle() { # <folder> <executable> <Info.plist> <bundle ID>
    mkdir -p "$1/Contents/MacOS" "$1/Contents/Resources"
    cp "$2" "$1/Contents/MacOS/"
    local program; program="$1/Contents/MacOS/$(basename "$2")"
    strip -S "$program"     # it names every source file with its place on this Mac
    # swift build gives the lowest macOS as the SDK too, and macOS 27 would draw the windows as those of an old app.
    vtool -set-build-version macos 26.0 27.0 -replace -output "$program" "$program"
    cp packaging/AppIcon.icns "$1/Contents/Resources/"
    cp "$3" "$1/Contents/Info.plist"
    plutil -replace CFBundleIdentifier -string "$4" "$1/Contents/Info.plist"
    plutil -replace CFBundleShortVersionString -string "$VERSION" "$1/Contents/Info.plist"
    plutil -replace CFBundleVersion -string "$BUILD" "$1/Contents/Info.plist"
}
# KEYCHAIN_HOME: a folder with a list of keychains of its own, so that the user's list stays as it is.
sign() { HOME="${KEYCHAIN_HOME:-$HOME}" codesign --force --options runtime --timestamp=none --sign "$IDENTITY" --entitlements "$1" "$2"; }

BIN=$(cd core && swift build -c release --show-bin-path)
bundle "$APP" "$BIN/Thanh" packaging/Thanh.plist "$ID"
bundle "$APP/Contents/Helpers/Thanh UI.app" "$BIN/thanh-ui" packaging/UI.plist "$ID.ui"
cp LICENSE NOTICE.md "$APP/Contents/Resources/"
sign packaging/UI.entitlements "$APP/Contents/Helpers/Thanh UI.app"
sign packaging/Thanh.entitlements "$APP"
codesign --verify --deep --strict "$APP"

rm -rf build/Thanh.app
mv "$APP" build/
rmdir build/new
echo "Built build/Thanh.app"
