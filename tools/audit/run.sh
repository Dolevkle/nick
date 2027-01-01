#!/bin/sh
set -e
cd "$(dirname "$0")/../.."
pages=build/audit/${1:-pages}
out=build/audit/${2:-now}
rm -rf "$out"
mkdir -p "$out"
[ "${3:-app}" != app ] || ls "$pages"/*.read | xargs -n 60 -P 4 "${BENCH:-build/bench-rel}" look
for part in 0 1 2 3 4 5; do
  ls "$pages"/*.read | awk -v part="$part" 'NR % 6 == part' | xargs "${BENCH:-build/bench-rel}" audit "${3:-app}" >"$out/$part.tsv" &
done
wait
python3 tools/audit/sum.py "$pages" "$out"
