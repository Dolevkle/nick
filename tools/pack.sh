#!/bin/sh
set -e
cd "$(dirname "$0")/.."
app=$1
dmg=${app%.app}.dmg
work=$(mktemp -d)
trap 'hdiutil detach -quiet -force "$work/disk" 2>/dev/null || true; rm -rf "$work"' EXIT
mkdir "$work/inside" "$work/disk"
cp -R "$app" "$work/inside/Nick.app"
ln -s /Applications "$work/inside/Applications"
rm -f "$dmg"
hdiutil create -quiet -volname Nick -srcfolder "$work/inside" -format UDZO "$dmg"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$work/disk" "$dmg"
packed=$work/disk/Nick.app
codesign --verify --strict --deep "$packed" || { echo "The signature did not survive the disk image"; exit 1; }
if grep -rqaF "$HOME" "$packed"; then echo "The app holds a path from this Mac"; exit 1; fi
if otool -L "$packed/Contents/MacOS/nick" | tail -n +2 | grep -vE '^	(/System/Library|/usr/lib)/'; then echo "The app needs a library that other Macs do not have"; exit 1; fi
