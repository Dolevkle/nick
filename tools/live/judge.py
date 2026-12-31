import re
import sys

folder = sys.argv[1]
nick, target, pasted, notes = (open(f"{folder}/{name}").read() for name in ("nick.log", "target.log", "pasted.txt", "timing.log"))
page = open("tools/live/page.html").read()
code = page.split("<pre id=code>")[1].split("</pre>")[0]
failed = False


def numbers(pattern, log=nick):
    return sorted(float(n) for n in re.findall(pattern, log, re.M))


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

taps = notes.count("key-down")
check("taps heard, four of them while Nick was held up", taps, taps == 29)

drop = re.search(r"drop picture (\d+) file (\d+)", target)

extra = int(re.search(r"displays (\d+)", target)[1]) - 1
third = [at.start() for at in re.finditer(r"^covered at", nick, re.M)][2]
waking, awake = nick[:third], nick[third:]
timing("key down to frozen, the first two after launch", r"key to (?:glass|other screen drawn) ([\d.]+)", 300, 450, waking)
timing("key down to frozen, the screen with the pointer", r"key to glass ([\d.]+)", 110, 140 + 30 * extra, awake)
if extra:
    timing(f"key down to frozen, {extra} more screens", r"key to other screen drawn ([\d.]+)", 110 + 60 * extra, 150 + 150 * extra, awake)
    timing(f"key down to text, {extra} more screens", r"other text read after (\d+)", 350 + 250 * extra, 700 + 400 * extra)
timing("Esc or a second tap to normal", r"leave to normal ([\d.]+)", 20 + 5 * extra, 45)
timing("key down to text, the screen with the pointer", r"^text read after (\d+)", 350, 700)


def stalls(log):
    return [float(n) for n in re.findall(r"late frame ([\d.]+)", log) if float(n) > 40]


pointing, _, dragging = nick.rpartition("uncovered at")
seen, pulled = stalls(pointing), stalls(dragging)
caused = min(2, sum(n > 110 for n in seen))
check("frames over 40 ms while pointing, without the two the test causes", len(seen) - caused, len(seen) - caused <= 1)
check("frames over 40 ms while macOS starts a drag", pulled, len(pulled) <= 2 and max(pulled, default=0) <= 90)
check("screens left frozen", len(covered) - len(uncovered), len(covered) == len(uncovered) > 0)
clicks, _ = heard("click")
check("clicks that reached the app while frozen", clicks, clicks == 0)
typed, all_typed = heard("key 7")
_, escapes = heard("key 53")
check("letters that reached the app while frozen", typed, typed == 0)
check("letters that reached the app before and after", all_typed, all_typed == 4)
check("Esc presses that reached the app", escapes, escapes == 0)
typing, by_escape = notes.count("left typing"), notes.count("left escape")
check("typing with Option held, or Esc, ends the freeze", f"{typing} and {by_escape}", typing >= 1 and typing + by_escape == 21)
copies = len(re.findall(r"copied \w+", notes))
check("an early click waits, then copies", f"{notes.count('early-click')} early clicks, {copies} copies", copies == 2)
check("code copied exactly", pasted == code, pasted == code)
check("piece dropped as picture and file", drop.groups() if drop else None, bool(drop) and int(drop[1]) > 0 and drop[1] == drop[2])
sys.exit(failed)
