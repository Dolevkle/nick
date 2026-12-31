#!/bin/sh
set -e
cd "$(dirname "$0")/../.."
out=build/audit/${1:-now}
rm -rf "$out"
mkdir -p "$out"
for part in 0 1 2 3 4 5; do
  ls build/audit/pages/*.read | awk -v part="$part" 'NR % 6 == part' | xargs "${BENCH:-build/bench-rel}" audit >"$out/$part.tsv" &
done
wait
python3 tools/audit/sum.py "$out"
