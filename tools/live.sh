#!/bin/sh
set -e
cd "$(dirname "$0")/.."
PATH="$HOME/.blood/bin:$PATH"
out=build/live
mkdir -p "$out"
app=$(mktemp -d)/Nick.app
tools/build.sh "$app" >/dev/null 2>&1
for tool in idle target drive paste screens; do clang -fobjc-arc "tools/live/$tool.m" -framework Cocoa -framework QuartzCore -o "$out/$tool"; done
for scale in 1 2; do
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --user-data-dir="$(mktemp -d)" --force-device-scale-factor=$scale \
    --window-size=1150,640 --hide-scrollbars --screenshot="$out/page-$scale.png" "file://$PWD/tools/live/page.html" >/dev/null 2>&1
done
rm -f "$out/timing.log" "$out/pasted.txt"
"$out/paste" nick-live clear
NICK_TRACE=1 NICK_PASTEBOARD=nick-live "$app/Contents/MacOS/nick" 2>"$out/first.log" & nick=$!
trap 'kill $nick 2>/dev/null' EXIT
for _ in $(seq 240); do grep -q 'alphabets ready' "$out/first.log" && break; sleep 1; done
kill $nick
"$out/idle" 30 "${1:-600}"
others=$(pgrep -f 'Nick.app/Contents/MacOS/nick' || true)
trap 'rm -f "$out/pasted.txt"; "$out/drive" release; kill $target $nick $screens 2>/dev/null; [ -z "$others" ] || kill -CONT $others' EXIT
[ -z "$others" ] || kill -STOP $others
"$out/screens" "${3:-0}" "${4:-0}" >"$out/screens.log" & screens=$!
for _ in $(seq 20); do grep -q '^ready' "$out/screens.log" && break; sleep 1; done
grep '^screen' "$out/screens.log"
"$out/target" "$out/page" "${2:-0}" >"$out/target.log" & target=$!
NICK_TRACE=1 NICK_LOG="$PWD/$out/timing.log" NICK_PASTEBOARD=nick-live "$app/Contents/MacOS/nick" 2>"$out/nick.log" & nick=$!
for _ in $(seq 30); do grep -q '^ready' "$out/nick.log" && break; sleep 1; done
origin=$(sed -n 's/^origin //p' "$out/target.log")
"$out/drive" $nick $origin >"$out/drive.log" || { cat "$out/drive.log"; exit 8; }
"$out/paste" nick-live >"$out/pasted.txt"
failed=0
/usr/bin/python3 tools/live/judge.py "$out" || failed=$?
[ $failed != 8 ] || exit 8
kill $nick
NICK_TRACE=1 NICK_PASTEBOARD=nick-live "$app/Contents/MacOS/nick" 2>"$out/plug.log" & nick=$!
for _ in $(seq 60); do grep -q 'alphabets ready' "$out/plug.log" && break; sleep 1; done
"$out/drive" $nick $origin $screens "$out/plug.log" || failed=1
exit $failed
