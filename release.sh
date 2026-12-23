#!/bin/bash
# Builds a universal app, has Apple notarize it, and writes the zip and checksum for a GitHub release to .build/release.
# Needs SIGN_IDENTITY (a Developer ID certificate) and NOTARY_KEY, NOTARY_KEY_ID and NOTARY_ISSUER (an App Store Connect API key).
set -euo pipefail
cd "$(dirname "$0")"
: "${SIGN_IDENTITY:?}" "${NOTARY_KEY:?}" "${NOTARY_KEY_ID:?}" "${NOTARY_ISSUER:?}"
name=$(/usr/libexec/PlistBuddy -c "Print CFBundleName" Info.plist)
ARCHS="arm64 x86_64" ./build.sh
out=.build/release
rm -rf "$out"
mkdir -p "$out"
zip="$out/$name.zip"
ditto -c -k --keepParent ".build/$name.app" "$zip"
xcrun notarytool submit "$zip" --key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER" --wait
xcrun stapler staple ".build/$name.app"
rm "$zip"
ditto -c -k --keepParent ".build/$name.app" "$zip"
spctl --assess --type execute --verbose ".build/$name.app"
(cd "$out" && shasum -a 256 "$name.zip" | tee SHA256SUMS)
