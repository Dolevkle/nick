import glob
import os
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from PIL import Image

WIDE, TALL, LEAST_INK, LEAST_SHIFT, TILED = 1280, 800, 24, 60, 0.95


def repeats(pixels):
    usual = np.median(pixels)
    for axis in (0, 1):
        turned = pixels if axis == 0 else pixels.T
        for shift in range(LEAST_SHIFT, len(turned) // 2 + 1):
            a, b = turned[shift:][::7, ::7], turned[:-shift][::7, ::7]
            busy = (abs(a - usual) > LEAST_INK) | (abs(b - usual) > LEAST_INK)
            if busy.sum() >= 400 and (abs(a - b)[busy] < 6).mean() > TILED:
                return True
    return False


def has_ink(pixels, row):
    cells = row.rstrip("\n").split("\t")
    if len(cells) != 8:
        return True
    x, y, w, h = (float(v) * 2 for v in cells[3:7])
    part = pixels[max(0, int(y)) : int(y + h), max(0, int(x)) : int(x + w)].reshape(-1, 3)
    return not part.size or (part.max(0) - part.min(0)).max() >= LEAST_INK


def clean(path):
    picture = Image.open(path)
    if repeats(np.asarray(picture.convert("L").resize((WIDE, TALL), 0)).astype(np.int16)):
        for end in ("png", "truth", "tree", "read"):
            if os.path.exists(f"{path[:-3]}{end}"):
                os.remove(f"{path[:-3]}{end}")
        return 1, 0
    pixels = np.asarray(picture.convert("RGB")).astype(np.int16)
    rows = open(f"{path[:-3]}truth").readlines()
    kept = [row for row in rows if has_ink(pixels, row)]
    if len(kept) < len(rows):
        open(f"{path[:-3]}truth", "w").writelines(kept)
    return 0, len(rows) - len(kept)


if __name__ == "__main__":
    with ProcessPoolExecutor(6) as pool:
        found = list(pool.map(clean, sorted(glob.glob(f"{sys.argv[1]}/*.png"))))
    print(sum(a for a, _ in found), "broken pictures and", sum(b for _, b in found), "rows nobody can see removed")
