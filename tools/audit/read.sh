#!/bin/sh
set -e
cd "$(dirname "$0")/../.."
bench=${BENCH:-build/bench-rel}
stale() { for p in build/audit/pages/*.png; do [ "${p%.png}.read" -nt "$bench" ] || echo "$p"; done; }
"$bench" settle
stale | xargs -P "${1:-4}" -I {} "$bench" save {}
