# Prototypes

Throwaway experiments that settled a question. Nothing here ships, and the gate does not scan it.

`feel/` is the one to try. Run `prototypes/feel/run.sh`, then hold the right Option key.

`things/` marks the events, cards, cells and buttons on a web page from its markup. It made the answers for
[docs/design.md](../docs/design.md), under "Whole things".

`icon/` holds the pictures the app shows to the world.

- `nick_icon.blood` draws six ideas for the icon. It runs in
  [Bloodshot](https://github.com/anomalyco/bloodshot), which pins an older Blood, so keep it in its own checkout.
  Copy the file to `src/examples/flagship/` there, build it with `./scripts/bloodshot build nick_icon`, and run
  `./target/nick_icon --set idea=0 --size 1024x1024 --scale 1 --still A.png --at f0`. The ideas are 0 cut (ours),
  1 ring, 2 peel, 3 ice, 4 pointer and 5 letter.
- `xcrun swift prototypes/icon/icon.swift A.png` turns a picture into `assets/AppIcon.icns` and `assets/icon.png`.
- `page.html` is the invented page in the README picture. Photograph it at 1200 by 700 points, then draw Nick over
  it with `bench film`.

`speed/watch.m` presses a key and times from outside until the screen stops showing the live colour, so any app can be
timed the same way. It looks about every 28 ms, and looking slows the Mac a little.
