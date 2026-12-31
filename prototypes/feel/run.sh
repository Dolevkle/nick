#!/bin/sh
# Builds the glow and peel prototype and starts it. Look for the red dot in the menu bar.
set -e
cd "$(dirname "$0")"
app=../../build/NickFeel.app
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/Info.plist"
clang -fobjc-arc -O2 -Wall feel.m -o "$app/Contents/MacOS/feel" \
  -framework Cocoa -framework Metal -framework MetalPerformanceShaders -framework QuartzCore \
  -framework ScreenCaptureKit -framework Vision -framework CoreImage -framework CoreMedia -framework CoreVideo -framework IOSurface
codesign -s - -f "$app" 2>/dev/null
[ "$1" = build ] || open "$app"
