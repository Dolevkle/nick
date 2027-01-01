#!/bin/sh
set -e
cd "$(dirname "$0")/.."
app=${1:-build/Nick.app}
lib=nick/mac/vendor/lib
swift=nick/mac/native/read.swift
mkdir -p "$(dirname "$app")" "$lib"
new=$(mktemp -d "$(dirname "$app")/building.XXXXXX")
trap 'rm -rf "$new"' EXIT
mkdir -p "$new/Nick.app/Contents/MacOS" "$new/Nick.app/Contents/Resources"
if [ ! -f "$lib/libnickread.a" ] || [ "$swift" -nt "$lib/libnickread.a" ] || [ nick/mac/native/edge.h -nt "$lib/libnickread.a" ]; then
  xcrun swiftc -O -parse-as-library -emit-library -static -swift-version 6 -target arm64-apple-macos26.0 \
    -import-objc-header nick/mac/native/edge.h -module-name NickRead "$swift" -o "$lib/libnickread.a"
fi
cp apps/nick-app/Info.plist "$new/Nick.app/Contents/Info.plist"
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$new/Nick.app/Contents/Info.plist")
/usr/libexec/PlistBuddy -c "Add :CFBundleVersion string $version" "$new/Nick.app/Contents/Info.plist"
cp assets/AppIcon.icns LICENSE THIRD-PARTY.md "$new/Nick.app/Contents/Resources/"
blood build nick_app.main --release --opt z --lto full -o "$new/Nick.app/Contents/MacOS/nick"
tools/sign.sh "$new/Nick.app"
if [ -d "$app" ]; then mv "$app" "$new/old.app"; fi
mv "$new/Nick.app" "$app"
