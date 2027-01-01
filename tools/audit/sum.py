import collections
import glob
import sys

KINDS = ["word", "line-prose", "line-single", "line-code", "line-mono", "sentence", "whole-prose", "whole-single", "whole-code", "cell", "loose-cell", "row", "picture"]


def bare(text):
    return "".join(c for c in text.lower() if c.isalnum())


def distance(a, b):
    row = list(range(len(b) + 1))
    for i, x in enumerate(a):
        corner, row[0] = row[0], i + 1
        for j, y in enumerate(b):
            corner, row[j + 1] = row[j + 1], min(corner + (x != y), row[j] + 1, row[j + 1] + 1)
    return row[-1]


def words_of(path):
    section, words = "", []
    for line in open(path):
        q = line.rstrip("\n").split("\t")
        if q[0] in ("first", "line", "table"):
            section = q[0]
        elif q[0] == "word" and section == "line":
            words.append((int(q[1]) + int(q[3]) / 2, int(q[2]) + int(q[4]) / 2, bare(q[5])))
    return words


def was_read(words, box, text):
    x, y, w, h = (2 * v for v in box)
    inside = sorted(collections.Counter(t for a, b, t in words if x - 6 <= a <= x + w + 6 and y - 6 <= b <= y + h + 6).elements())
    return distance("".join(sorted("".join(inside))), "".join(sorted(bare(text)))) * 10 <= max(len(bare(text)), 1)


boxes, words = {}, {}
for path in glob.glob(f"{sys.argv[1]}/*.truth"):
    page = path.split("/")[-1][:-6]
    words[page] = words_of(f"{path[:-6]}.read")
    for line in open(path):
        q = line.rstrip("\n").split("\t")
        if len(q) == 8:
            boxes[page, q[0], f"{int(float(q[1]))},{int(float(q[2]))}", q[7]] = [float(v) for v in q[3:7]]
rows = [line.rstrip("\n").split("\t") for path in glob.glob(f"{sys.argv[2]}/*.tsv") for line in open(path) if line.count("\t") >= 6]
pages = sorted({r[0] for r in rows})
held = {p for p in pages if sum(map(ord, p.rsplit("-", 1)[0])) % 4 == 0}
print(len(pages), "screens,", len({p.rsplit("-", 1)[0] for p in pages}), "sites,", len(held), "screens held back")
for title, keep in (("tuned on", lambda p: p not in held), ("held back", lambda p: p in held)):
    tally = collections.defaultdict(collections.Counter)
    readable = collections.defaultdict(lambda: [0, 0])
    for r in rows:
        if not keep(r[0]):
            continue
        tally[r[1]][r[2]] += 1
        box = boxes.get((r[0], r[1], r[3], r[4]))
        if r[1] != "picture" and box and was_read(words[r[0]], box, r[4]):
            readable[r[1]][0] += r[2] == "right"
            readable[r[1]][1] += 1
    print(title)
    for kind in KINDS:
        seen, total = tally[kind], sum(tally[kind].values())
        if not total:
            continue
        rest = "  ".join(f"{k} {n}" for k, n in seen.most_common() if k != "right")
        right, count = readable[kind]
        clear = f"{right / count * 100:5.1f}% of {count:4} read well" if count else " " * 26
        print(f"  {kind:14} {seen['right'] / total * 100:5.1f}% of {total:4}   {clear}   {rest}")
false = collections.Counter(r[0] for r in rows if r[6].endswith("Table") and r[1] not in ("cell", "row", "picture"))
print("text inside a table that is not one:", sum(false.values()), "on", len(false), "screens:", ", ".join(f"{p} {n}" for p, n in false.most_common(8)))
