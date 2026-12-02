#!/bin/bash
# Build a universal (arm64 + x86_64) Release app and package it as a DMG.
# Usage: macos/scripts/make-dmg.sh <version> [output-dir]
# Signing: ad-hoc by default. Set APPLE_SIGNING_IDENTITY (Developer ID Application: …) to sign with it, and
# APPLE_ID / APPLE_PASSWORD / APPLE_TEAM_ID to notarize the DMG.
set -euo pipefail
VERSION=${1:?version, e.g. 0.2.0}
OUT=${2:-"$PWD/dist"}
cd "$(dirname "$0")/.."            # macos/
DERIVED="$OUT/derived"
mkdir -p "$OUT"

command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate

xcodebuild -project MeowGit.xcodeproj -scheme MeowGit -configuration Release \
  -derivedDataPath "$DERIVED" ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" \
  CODE_SIGNING_ALLOWED=NO build | tail -3

APP="$DERIVED/Build/Products/Release/Meow Git.app"
[ -d "$APP" ] || { echo "build produced no app"; exit 1; }

IDENTITY=${APPLE_SIGNING_IDENTITY:--}
codesign --force --deep --options runtime --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"
lipo -archs "$APP/Contents/MacOS/Meow Git"

STAGE="$OUT/dmg-stage"; rm -rf "$STAGE"; mkdir -p "$STAGE"
ditto "$APP" "$STAGE/Meow Git.app"
ln -s /Applications "$STAGE/Applications"
DMG="$OUT/Meow-Git-$VERSION.dmg"; rm -f "$DMG"
hdiutil create -volname "Meow Git $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"

if [ "$IDENTITY" != "-" ]; then
  codesign --force --sign "$IDENTITY" "$DMG"
  if [ -n "${APPLE_ID:-}" ] && [ -n "${APPLE_PASSWORD:-}" ] && [ -n "${APPLE_TEAM_ID:-}" ]; then
    xcrun notarytool submit "$DMG" --apple-id "$APPLE_ID" --password "$APPLE_PASSWORD" --team-id "$APPLE_TEAM_ID" --wait
    xcrun stapler staple "$DMG"
  fi
fi
shasum -a 256 "$DMG" | tee "$DMG.sha256"
echo "$DMG"
