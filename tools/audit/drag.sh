#!/bin/sh
set -e
cd "$(dirname "$0")/../.."
page=$1 x=$2 y=$3 out=build/audit/drag/$4
mkdir -p build/audit/drag
pipe=$(mktemp -u)
mkfifo "$pipe"
left=$(awk "BEGIN{v=($x-300)*2; if(v<0)v=0; if(v>1160)v=1160; print v}")
top=$(awk "BEGIN{v=($y-130)*2; if(v<0)v=0; if(v>1000)v=1000; print v}")
ffmpeg -loglevel error -y -f rawvideo -pix_fmt bgra -s 2560x1600 -r 60 -i "$pipe" -filter_complex \
  "[0]crop=1400:600:$left:$top,scale=700:-2,split[a][b];[a]select='eq(n,53)+eq(n,95)+eq(n,137)+eq(n,179)+eq(n,241)+eq(n,276)',tile=2x3[t];[b]format=yuv420p[v]" \
  -map "[t]" -frames:v 1 "$out.png" -map "[v]" -c:v h264_videotoolbox -b:v 5M "$out.mp4" &
exec 3>"$pipe"
to=$(awk "BEGIN{print $x+90}") down=$(awk "BEGIN{print $y+70}")
film() { "${BENCH:-build/bench-rel}" film "build/audit/pages/$page.png" 2 "$pipe" "$@"; }
film "$x,$y,900" "$x,$y,700,smaller" "$x,$y,700,smaller" "$x,$y,700,smaller"
film "$x,$y,900" "$to,$down,800,pull" "$to,$down,400,drop"
exec 3>&-
wait
rm -f "$pipe"
