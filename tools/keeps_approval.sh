#!/bin/sh
set -e
cd "$(dirname "$0")/.."
app=$1
rule=$(codesign -d -r- "$app" 2>/dev/null | sed 's/^# //; s/^designated => //')
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp -R "$app" "$work/next.app"
cp -R "$app" "$work/stranger.app"
cp -R "$app" "$work/namesake.app"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion 999" "$work/next.app/Contents/Info.plist"
tools/sign.sh "$work/next.app"
NICK_DEVELOPER_ID= NICK_SIGNING="$work/other/signing" tools/sign.sh "$work/namesake.app" >/dev/null
codesign -s - -f -i app.nick "$work/stranger.app" 2>/dev/null
accepts() { codesign --verify -R="$rule" "$1" 2>/dev/null; }
accepts "$app" || { echo "Nick does not match its own identity: $rule"; exit 1; }
accepts "$work/next.app" || { echo "The next build would lose its approval: $rule"; exit 1; }
for other in stranger namesake; do
  if accepts "$work/$other.app"; then echo "Another app that calls itself Nick would get its approval: $rule"; exit 1; fi
done
codesign -dv "$app" 2>&1 | grep -q "flags=.*runtime" || { echo "Another program could load its own code into Nick"; exit 1; }
