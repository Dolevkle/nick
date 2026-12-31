#!/bin/sh
set -e
cd "$(dirname "$0")/../.."
out=build/audit/things
mkdir -p "$out"
chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
page="file://$PWD/tools/audit/things.html"
shot() { "$chrome" --headless=new --user-data-dir="$(mktemp -d)" --force-device-scale-factor=2 --window-size=1280,3040 --hide-scrollbars "$@" 2>/dev/null; }
shot --screenshot="$out/all.png" "$page" &
shot --screenshot="$out/marks.png" "$page#marks" &
shot --dump-dom "$page" >"$out/page.txt" &
wait
python3 - "$out" <<'PY'
import html, json, re, sys
out = sys.argv[1]
rows = json.loads(html.unescape(re.search(r'data-rows="(.*?)"', open(f"{out}/page.txt").read())[1]))
for page in range(4):
    kept = [row.split("\t", 1)[1] for row in rows if row.startswith(f"{page}\t")]
    open(f"{out}/things-{page}.truth", "w").write("\n".join(kept) + "\n")
    print(page, len(kept))
PY
for n in 0 1 2 3; do ffmpeg -loglevel error -y -i "$out/all.png" -vf "crop=2560:1520:0:$((n * 1520))" "$out/things-$n.png"; ffmpeg -loglevel error -y -i "$out/marks.png" -vf "crop=2560:1520:0:$((n * 1520))" "$out/marks-$n.png"; done
