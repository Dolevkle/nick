#!/bin/sh
set -e
cd "$(dirname "$0")/.."
PATH="$HOME/.blood/bin:$PATH"
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" apps/nick-app/Info.plist)
tag=v$version
git fetch -q --tags origin main
[ -z "$(git status --porcelain)" ] || { echo "Commit your changes first."; exit 1; }
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "Release from main, as it is on GitHub."; exit 1; }
if git rev-parse -q --verify "refs/tags/$tag" >/dev/null || gh release view "$tag" >/dev/null 2>&1; then
  echo "$tag exists. Raise CFBundleShortVersionString in apps/nick-app/Info.plist."
  exit 1
fi
NICK_DEVELOPER_ID=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"$/\1/p' | head -1)
export NICK_DEVELOPER_ID
blood run gate.main
app=build/release/Nick.app
dmg=build/release/Nick.dmg
tools/build.sh "$app"
tools/pack.sh "$app"
notes="Open \`Nick.dmg\` and drag Nick to Applications. It needs a Mac with Apple silicon and macOS 26 or later."
if [ -n "$NICK_DEVELOPER_ID" ]; then
  codesign -s "$NICK_DEVELOPER_ID" --timestamp "$dmg"
  xcrun notarytool submit "$dmg" --keychain-profile nick --wait
  xcrun stapler staple "$dmg"
  spctl -a -t open --context context:primary-signature "$dmg"
else
  notes="$notes

Apple has not checked this version, so macOS blocks it the first time. Try to open it once, then press **Open Anyway** in System Settings, Privacy & Security."
  echo "No Apple developer certificate on this Mac, so people have to press Open Anyway."
fi
gh release create "$tag" "$dmg" --draft --target "$(git rev-parse HEAD)" --title "Nick $version" --notes "$notes

\`shasum -a 256 Nick.dmg\`
$(shasum -a 256 "$dmg" | cut -d' ' -f1)"
echo "The draft is ready. Look at it, then press Publish on GitHub."
