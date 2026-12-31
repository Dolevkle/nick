import re
import sys

folder = sys.argv[1]
nick, target, pasted, notes, drive = (open(f"{folder}/{name}").read() for name in ("nick.log", "target.log", "pasted.txt", "timing.log", "drive.log"))
page = open("tools/live/page.html").read()
code = page.split("<pre id=code>")[1].split("</pre>")[0]
failed = False


def numbers(pattern, log=nick):
    return sorted(float(n) for n in re.findall(pattern, log, re.M))


def distance(a, b):
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        corner, row[0] = row[0], i
        for j, y in enumerate(b, 1):
            corner, row[j] = row[j], min(corner + (x != y), row[j] + 1, row[j - 1] + 1)
    return row[-1]


def check(name, value, passed):
    global failed
    failed = failed or not passed
    print("ok  " if passed else "FAIL", name, value)


def timing(name, pattern, median, slowest, log=nick):
    found = numbers(pattern, log)
    if not found:
        return check(name, "never measured", False)
    middle = found[len(found) // 2]
    check(name, f"median {middle:.1f} ms, slowest {found[-1]:.1f} ms, {len(found)} times", middle <= median and found[-1] <= slowest)


covered, uncovered = numbers(r"^covered at ([\d.]+)"), numbers(r"^uncovered at ([\d.]+)")
spans = list(zip(covered, uncovered))


def heard(what):
    times = [float(n) for n in re.findall(rf"^{what} at ([\d.]+)", target, re.M)]
    return sum(any(a <= t <= b for a, b in spans) for t in times), len(times)


strangers = re.findall(r"^(.+) came to the front", target, re.M)
if notes.count("left elsewhere"):
    print("disturbed,", ", ".join(strangers) or "something", "came to the front and Nick left for it")
    sys.exit(8)

check("crashes", nick.count("blood crash"), "blood crash" not in nick)
taps = notes.count("key-down")
check("taps heard, four of them while Nick was held up", taps, taps == 31)

drops = re.findall(r"drop picture (\d+) file (\d+)", target)

is_sharp = "sharpness 2" in target
extra = int(re.search(r"displays (\d+)", target)[1]) - 1
third = [at.start() for at in re.finditer(r"^covered at", nick, re.M)][2]
waking, awake = nick[:third], nick[third:]
says_when_shown = len(numbers(r"key to glass ([\d.]+)", awake)) * 2 > len(numbers(r"key to pointer screen drawn ([\d.]+)", awake))
timing("key down to frozen, the first two after launch", r"key to (?:glass|\w+ screen drawn) ([\d.]+)", 350, 420 + 80 * extra, waking)
timing("key down to frozen, the screen with the pointer", r"key to glass ([\d.]+)" if says_when_shown else r"key to pointer screen drawn ([\d.]+)", 110, 140 + 30 * extra, awake)
if extra:
    timing(f"key down to frozen, {extra} more screens", r"key to other screen drawn ([\d.]+)", 110 + 60 * extra, 150 + 150 * extra, awake)
    timing(f"key down to text, {extra} more screens", r"other text read after (\d+)", 450 + 250 * extra, 800 + 400 * extra)
timing("Esc or a second tap to normal", r"leave to normal ([\d.]+)", 20 + 5 * extra, 45)
timing("key down to text, the screen with the pointer", r"^text read after (\d+)", 350 if is_sharp else 420, 700)


def stalls(log):
    return [float(n) for n in re.findall(r"late frame ([\d.]+)", log) if float(n) > 40]


starts, ends = ([at.start() for at in re.finditer(rf"^{word} at", nick, re.M)] for word in ("covered", "uncovered"))
first_drag, second_drag = slice(ends[-3], starts[-2]), slice(ends[-2], starts[-1])
pointing, dragging = nick[: ends[-3]] + nick[starts[-2] : ends[-2]] + nick[starts[-1] :], nick[first_drag] + nick[second_drag]
seen, pulled = stalls(pointing), stalls(dragging)
caused = min(2, sum(n > 110 for n in seen))
check("frames over 40 ms while pointing, without the two the test causes", len(seen) - caused, len(seen) - caused <= (1 if is_sharp else 2))
check("frames over 40 ms while macOS starts a drag, twice", pulled, len(pulled) <= 4 and max(pulled, default=0) <= 90)
check("screens left frozen", len(covered) - len(uncovered), len(covered) == len(uncovered) > 0)
clicks, _ = heard("click")
check("clicks that reached the app while frozen", clicks, clicks == 0)
typed, all_typed = heard("key 7")
_, escapes = heard("key 53")
check("letters that reached the app while frozen", typed, typed == 0)
check("letters that reached the app before and after", all_typed, all_typed == 4)
check("Esc presses that reached the app", escapes, escapes == 0)
typing, by_escape = notes.count("left typing"), notes.count("left escape")
check("typing with Option held, or Esc, ends the freeze", f"{typing} and {by_escape}", typing >= 1 and typing + by_escape == 22)
copies = len(re.findall(r"copied \w+", notes))
waited = [int(n) for n in re.findall(r"\t(\d+)\tcopied ", notes)][:1] or [9999]
check("key down to the copy, for a click right after it", f"{waited[0]} ms", waited[0] <= (1000 if is_sharp else 1400))
check("an early click waits, then copies", f"{notes.count('early-click')} early clicks, {copies} copies", copies == 2)
wrong = distance(pasted, code) * 100 / len(code)
check(f"wrong characters in the copied code, on a screen that is {'' if is_sharp else 'not '}sharp", f"{wrong:.1f}%", wrong <= (0 if is_sharp else 4))
check("pieces dropped as picture and file, one after a drag that began too early", drops, len(drops) == 2 and all(int(picture) > 0 and picture == file for picture, file in drops))
since, until = (float(n) for n in re.search(r"arrow from ([\d.]+) to ([\d.]+)", drive).groups())
check("an arrow key with Option held keeps the freeze", until - since, any(a <= since and until <= b for a, b in spans))
sized = [at for at in numbers(r"^sized at ([\d.]+)") if since <= at <= until]
check("the same arrow key asks for a smaller piece", f"{len(sized)} times", len(sized) == 1)
sys.exit(failed)
