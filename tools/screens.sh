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
failed=0
check() {
  name=$1 scale=$2 size=$3 rule=$4
  mkdir -p "$out/$name"
  cp "$out"/*.html "$out"/*.truth "$out/$name/"
  ls "$out/$name"/*.html | xargs -P 4 -I {} sh -c '
    "$0" --headless=new --user-data-dir="$(mktemp -d)" --force-device-scale-factor="$2" --window-size="$3" \
      --hide-scrollbars --screenshot="${1%.html}.png" "file://$PWD/$1" >/dev/null 2>&1' "$chrome" {} "$scale" "$size"
  echo "$name, $size at $scale"
  ls "$out/$name"/*.png | xargs -P 4 -I {} build/bench score {} "$scale" $rule || failed=1
}
check window 2 900,560
check window-not-sharp 1 900,560 elsewhere
check laptop 2 1512,982 elsewhere
check monitor-not-sharp 1 2560,1440 elsewhere
check monitor-sharp 2 2560,1440 elsewhere
exit $failed
