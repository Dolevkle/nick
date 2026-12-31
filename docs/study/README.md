# The five-minute test

It shows where a person who has never seen Nick gets stuck. You watch and stay silent.

## Before the person arrives

1. Open `docs/study/task.html` in Safari. Live Text does not work on pictures in Chrome.
2. Open Nick and allow Screen Recording.
3. In Nick's menu, choose **Timing log**, then **On**. Choose the version under test in **Show what I can grab** and
   **How much I grab**.
4. Quit every app that shows private content. The page holds only made-up content.
5. Press Shift-Command-5 and choose to record the whole screen. Put a phone where it sees the hands, not the face.

## Ask for consent

Read this aloud. Start only after a clear yes.

> I am testing an app, not you. I would like to record this screen and your hands for five minutes. Only
> the people working on the app will see it, and I will delete it when the test is written up. You can stop at any time,
> and I will delete it then too. Is that all right?

## The test

Give one tool, let the person do both tasks, then give the other tool. Use the order in the table.

| Person | First | Second |
|---|---|---|
| 1, 3, 5 | Nick | Live Text |
| 2, 4 | Live Text | Nick |

For Nick, say: "An app called Nick is running. Press Start, then do the two things on the right."

For Live Text, say: "Use only what this Mac and Safari already have. Press Start, then do the two things on the right."

- Say nothing else. If the person asks, answer "What would you try?"
- Stop a tool after two and a half minutes. A task that is not done by then is a failure.
- Write down what the person tried just before each pause longer than three seconds.

The second tool always gets a small advantage, because the person has already seen the page. That is why the order changes.

## Write down

One row for each person and tool. Keep the failures.

| Person | Tool | First | Code, seconds | Shoe, seconds | First grab, seconds | Wrong grabs | Where they got stuck, in their words |
|---|---|---|---|---|---|---|---|
| | | | | | | | |

The page shows the two task times. For the rest, run this on the log:

```sh
blood run bench.main study ~/Library/Logs/Nick/timing.log
```

Then move the log to a folder for that person, so the next person starts with an empty one. The summary counts
every grab. Only the recording can tell you whether a grab was a wrong one.

## What people expect to take

This part takes two minutes and asks what a whole thing is. Do it first, before the person has seen Nick choose anything.

1. Open `docs/study/things.html` in any browser, in a window at least 1280 points wide.
2. Say: "Imagine you point at the red dot. Draw a box around the thing you would expect to take." Say nothing more.
3. After the last dot the page shows a table. Copy it into your notes. The person's boxes stay on this Mac.

`shared` says how much of the person's box and Nick's box overlap. People draw loosely, so read 70% and more as the
same choice. When three of five people draw the same box and it is not Nick's, change Nick. When people disagree with
each other, keep what Nick does. Nobody has taken this part yet.

## How sure five people can make you

| Seen | What it supports |
|---|---|
| 5 of 5 finish | At least 55% of people like them would finish, with 95% confidence |
| 4 of 5 finish | At least 34% would |
| A problem that stops 1 in 3 people | Five people show it at least once 87% of the time |
| A problem that stops 1 in 10 people | Five people miss it 59% of the time |

Five people find the big problems. They cannot prove that one version beats another unless the difference is
huge. When two versions come out close, keep the simpler one.

Use five new people for the final test. Anyone from the first round already knows how Nick works.
