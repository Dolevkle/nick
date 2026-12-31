import re
import sys

folder = sys.argv[1]
nick, target, pasted, notes = (open(f"{folder}/{name}").read() for name in ("nick.log", "target.log", "pasted.txt", "timing.log"))
page = open("tools/live/page.html").read()
code = page.split("<pre id=code>")[1].split("</pre>")[0]
failed = False


def numbers(pattern):
    return sorted(float(n) for n in re.findall(pattern, nick, re.M))


def check(name, value, passed):
    global failed
    failed = failed or not passed
    print("ok  " if passed else "FAIL", name, value)


def timing(name, pattern, median, slowest):
    found = numbers(pattern)
    if not found:
        return check(name, "never measured", False)
    middle = found[len(found) // 2]
    check(name, f"median {middle:.1f} ms, slowest {found[-1]:.1f} ms, {len(found)} times", middle <= median and found[-1] <= slowest)


covered, uncovered = numbers(r"^covered at ([\d.]+)"), numbers(r"^uncovered at ([\d.]+)")
spans = list(zip(covered, uncovered))


def heard(what):
    times = [float(n) for n in re.findall(rf"^{what} at ([\d.]+)", target, re.M)]
    return sum(any(a <= t <= b for a, b in spans) for t in times), len(times)


taps = notes.count("key-down")
check("taps heard, four of them while Nick was held up", taps, taps == 29)

drop = re.search(r"drop picture (\d+) file (\d+)", target)

extra = int(re.search(r"displays (\d+)", target)[1]) - 1
timing(f"key down to frozen, {extra + 1} displays", r"key to glass ([\d.]+)", 110 + 25 * extra, 140 + 90 * extra)
timing("Esc or a second tap to normal", r"leave to normal ([\d.]+)", 20, 45)
timing("key down to text", r"text read after (\d+)", 350, 700)
stalls = [n for n in numbers(r"late frame ([\d.]+)") if n > 40]
caused = min(2, sum(n > 110 for n in stalls))
check("frames over 40 ms, without the two the test causes", len(stalls) - caused, len(stalls) - caused <= 1)
check("screens left frozen", len(covered) - len(uncovered), len(covered) == len(uncovered) > 0)
clicks, _ = heard("click")
check("clicks that reached the app while frozen", clicks, clicks == 0)
typed, all_typed = heard("key 7")
_, escapes = heard("key 53")
check("letters that reached the app while frozen", typed, typed == 0)
check("letters that reached the app before and after", all_typed, all_typed == 4)
check("Esc presses that reached the app", escapes, escapes == 0)
check("typing with Option held ends the freeze", notes.count("left typing"), notes.count("left typing") == 1)
copies = notes.count("copied text")
check("an early click waits, then copies", f"{notes.count('early-click')} early clicks, {copies} copies", copies == 2)
check("code copied exactly", pasted == code, pasted == code)
check("piece dropped as picture and file", drop.groups() if drop else None, bool(drop) and int(drop[1]) > 0 and drop[1] == drop[2])
sys.exit(failed)
