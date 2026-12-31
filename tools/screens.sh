#!/bin/sh
set -e
PATH="$HOME/.blood/bin:$PATH"
cd "$(dirname "$0")/.."
out=build/screens
mkdir -p "$out"
blood build bench.main -o build/bench >/dev/null 2>&1
build/bench screens "$out"
build/bench settle
chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
ls "$out"/*.html | xargs -P 4 -I {} sh -c '
  "$0" --headless=new --user-data-dir="$(mktemp -d)" --force-device-scale-factor=2 --window-size=900,560 \
    --hide-scrollbars --screenshot="${1%.html}.png" "file://$PWD/$1" >/dev/null 2>&1' "$chrome" {}
ls "$out"/*.png | xargs -P 3 -n 1 build/bench score
