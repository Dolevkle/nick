# Nick

Nick is a Mac app written in Blood. Tap a key and the screen freezes, so anything on it can be
grabbed. Load the `blood` skill in `.claude/skills/blood` before you touch a `.blood` file.

## Check your work

`blood run gate.main` runs every check, here and in CI. While you edit, `blood test nick` is faster.
If a check stops you, fix the code. Do not add an entry to `allow` in `blood-lint.json`.

After a change to reading, tables or redaction, run `tools/screens.sh`. After a change to the overlay, the
key or dragging, run `tools/live.sh`. It moves the pointer and types, so it waits until nobody uses the Mac.
Do not run it while anything records the screen. macOS then stops answering Nick's own captures.

After a change to how text is split into paragraphs, sentences or lines, run `tools/audit/read.sh` and
`tools/audit/run.sh`. They grab from real pages and compare with what the page says. See
[docs/design.md](docs/design.md).

Do not write comments. The gate refuses them. Put the why in [docs/design.md](docs/design.md).

## Where things go

| Package | Holds | May touch macOS |
|---|---|---|
| `nick` | Every decision: session, hit-testing, tables, redaction, springs | No. The compiler and the gate refuse it |
| `nick/mac` | Thin calls to macOS, native code in `nick/mac/native` | Yes |
| `apps/nick-app` | The loop that joins the two | Only through `nick/mac` |
| `tools/gate` | The check command and our source rules | Files and processes only |
| `tools/bench` | Screens with known answers, and films of the overlay | Through `nick/mac` |
| `assets` | The icon and the README picture. `prototypes/README.md` says how to remake them | Not code |
| `prototypes` | Throwaway experiments. Never import from here | Not checked |

Put a decision in `nick`, even a small one, so a test can reach it without a screen.

## Rules no check can hold

- A frozen frame lives in memory and dies with its session or drag, whichever ends last.
- Nothing from the screen leaves the Mac. Ask the owner before you add anything that sends data.
- Everything that leaves Nick is built from a `Grab`. Do not add a second way out.
- When a trade-off costs speed or feel, tell the owner before you make it.
- Say `Bounded` or `Sampled` when a check did not cover everything. Only `Proved` is a proof.
- Test with made-up emails and card numbers, never real ones.

## Which guide to read

| Task | Command |
|---|---|
| Syntax, ownership, errors | `blood guide language`, `blood guide ownership`, `blood guide effects` |
| Names | `blood guide naming` |
| Calling C, Objective-C or Swift | `blood guide ffi` |
| Properties and models | `blood guide testing` |
| Slow code | `blood guide perf` |
| A refusal you do not understand | `blood guide traps` |

[docs/release.md](docs/release.md) says how to make a release. Only the owner publishes one.
[docs/rules.md](docs/rules.md) lists each rule and what enforces it.
[docs/design.md](docs/design.md) explains the shape of the code and the choices behind it.
[docs/study/README.md](docs/study/README.md) is the test with people who have never seen Nick.

Blood is pinned in `workspace.blood`. It changes without backward compatibility, so an upgrade is its
own change: move the pin and the skill together. The gate refuses a mismatch. `tools/setup.sh` and CI read
the pin.
