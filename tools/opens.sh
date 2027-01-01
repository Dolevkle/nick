#!/bin/sh
set -e
[ -n "$CI" ] || { echo "This starts a second Nick, which could touch the approval of yours. It runs on GitHub only."; exit 1; }
cd "$(dirname "$0")/.."
work=$(mktemp -d)
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$work" build/check/Nick.dmg
cp -R "$work/Nick.app" /Applications/
hdiutil detach -quiet "$work"
NICK_TRACE=1 /Applications/Nick.app/Contents/MacOS/nick 2>"$work.log" & nick=$!
for _ in $(seq 90); do grep -q '^ready' "$work.log" && break; sleep 1; done
sleep 3
cat "$work.log"
grep -q '^ready' "$work.log" && kill "$nick"
