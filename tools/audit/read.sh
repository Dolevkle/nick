#!/bin/sh
set -e
cd "$(dirname "$0")/../.."
bench=${BENCH:-build/bench-rel}
pages=build/audit/${1:-pages}
stale() { for p in "$pages"/*.png; do [ "${p%.png}.read" -nt "$bench" ] || echo "$p"; done; }
"$bench" settle
stale | xargs -P "${2:-4}" -I {} "$bench" save {}
