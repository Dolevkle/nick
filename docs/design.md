# Design

Nick has one loop. macOS sends events, `nick` decides, and `nick/mac` carries the decision out.

```text
key, clicks, drag, timer        commands
nick/mac  ───────────────▶  Session.step  ───────────────▶  nick/mac
frame, words, masks  ──▶  blocks_of, Secrets.scan, hit  ──▶  Grab  ──▶  pasteboard, drag
```

## Two shapes considered

**On `pkg/ui`.** Less native code. But in v0.0.28 its Mac shell never reports a hotkey being released, it
has no drag out, and I found no way to give it our own glow and peel shaders. Session state would be
split between its window loop and ours.

**On our own thin macOS layer.** About one native file with a C interface: key, capture, overlay,
drawing, drag, pasteboard. Blood owns the loop and all state. **Chosen**, because each piece of state then
has one owner, and the three things Nick is about are the three things `pkg/ui` lacks.

## Modules in `nick`

| Module | Owns | Main entry |
|---|---|---|
| `session` | What the overlay does, and when a session ends | `Session.step(event, mut commands)` |
| `geometry` | `Point`, `Pixel`, `Area`, `Display`, as separate types | `Display.to_pixel`, `Display.to_point` |
| `hit` | Which item the pointer means | `hit(items, at, reach)` |
| `text` | Lines, blocks, indentation, blank lines, which way a row reads | `blocks_of`, `Block.layout` |
| `spacing` | Where one word ends and the next begins, measured on the screen | `Picture.spaced` |
| `parts` | Columns, paragraphs, sentences and rows inside a block | `columns_of`, `Layout.paragraphs` |
| `wall` | Where one window ends and the next begins, and what deserves a second look | `Picture.rooms`, `Rooms.doubt_cards` |
| `ink` | Correcting a reading from the letter shapes on the screen itself | `Ink.reread` |
| `grid`, `table` | Finding tables Apple misses. Rows, merged cells, tab separated text and HTML | `grids_in`, `Table.from_cells` |
| `things` | What counts as one thing: an event, a message, a cell, a card, a button | `Things.read`, `Things.choice`, `Things.part` |
| `flow` | Which words an app shows as one text, and which tables are only text laid out in a grid | `Page.arranged` |
| `told` | Tables an app lists itself: their cells, and which words stand in each | `Page.with_flows` |
| `listing` | Code an app shows: its rows, its indents and the width of a letter | `Page.with_flows` |
| `relook` | A second look at code, and how two readings of one row become one | `Page.code_sheets`, `Page.with_code_read` |
| `shape` | Telling thin signs in code apart by how they are drawn | `Page.with_code_read` |
| `alike` | Letters that look the same in two alphabets, and zeros read as the letter O | `Page.read` |
| `look` | How each word is drawn, so a name, a time and a text can be told apart | `Page.passages` |
| `figure` | Cutting charts and pictures from a flat background | `figures_in`, `Picture.clean_edges` |
| `secret` | Finding emails and card numbers | `Secrets.scan` |
| `conceal` | Destroying private pixels | `Picture.conceal` |
| `page` | Everything found on one frozen frame, with its secrets | `Page.read` |
| `shelf` | Which reading of each screen counts, and when everything is read | `Shelf.put`, `Shelf.next_regroup` |
| `approval` | What to do when Nick may not look | `Approval.step` |
| `grab` | The only thing that can leave Nick | `Grab.from_block`, `from_table`, `from_cutout`, each for the whole piece or a `Slice` of it |
| `guide` | What the screen tells the person to do next | `Guide.hint`, `Hint.line` |
| `diary` | What the opt-in timing log may say | `Note.line` |
| `outline`, `fluid`, `feel` | The edge blood follows, the blood itself, the lift | `Scene` |

A `Grab` is built from a `Page`, and a `Page` always carries the secrets found on its own frame. A cut-out
from another frame is refused. That is how nothing leaves before the search.

## Threads

macOS needs its main thread for windows and drags. A drag blocks that thread, so Nick's loop runs on a
second one. Two more read pages and prepare the grab, so slow reading never costs a frame.

Two readers can end in any order, and the apps can answer at any moment between them. `Shelf` settles that. The close
reading always beats the quick one. A private detail that any reading found stays hidden, even when that reading came
too late to be used. When the apps answer while a page is being read, the page is grouped again. Nick lost both the late
detail and the late answer until `nick/shelf_model_tests.blood` tried every order.

## Reading text

1. Apple's text request reads the whole screen. The glow works from this moment.
2. `wall` cuts lines that run across two windows, and finds where a card ends, so a heading above a code box
   stays out of the code. Cut lines, and lines Apple read upside down, are read
   again from a small crop.
3. Apple's table request runs. Then every piece of text inside a window or card is read again close up,
   at about 45 ms each and at most 12 pieces.
4. `ink` groups identical letter shapes. Both readings vote on what each shape is, and the votes correct
   the text. A letter only changes to something one of the readings saw.

5. `spacing` measures the blank between words, since Apple's boxes run into it. `parts` then splits each block
   into columns and paragraphs from those gaps.

QR codes and barcodes are found beside the text and arrive with the table reading. A code is a block of one word. Its
area is the code and its word is what the code says, so copying, dragging and the search for private details need
nothing new. A code wins over a picture on the same spot, and letters read inside it are dropped. Only the code itself is
covered when it holds a private detail. The usual margin grows with height and hid the code next to it. Looking for
codes did not slow the first reading, 88 ms with and without on a laptop screen, the median of 15.

A page that Apple reads with little confidence is read once more in whatever language it finds. That costs about
280 to 650 ms on Arabic, Korean and Japanese pages and nothing on English ones.

macOS compiles its text model once for every new build of an app, and saves the result. Sometimes the result is
bad and misses whole passages from then on. Four of about twenty builds had one, always while several compiled at
once. Before Nick says it is ready it therefore reads a made-up page with known words. If words are missing it
throws its own saved model away and tries again, twice at most. The page has lines of eight lengths, because one bad
model read every long line and lost the ones 21 to 33 times as wide as tall. It had passed a page where all lines were
equally long, and took web paragraphs from 95% to 87%. On the new page it finds 88% of the words, and good ones find all.
Nick asks for 98%. The check takes about 0.2 seconds, and a new model
40 to 60. Once it is ready, Nick also reads a made-up Arabic page, because the first page in another alphabet
otherwise waits 28 seconds, once per build.

Private details are searched in the first reading, the corrected reading, every column and both versions of each table.
A correction can therefore never hide a secret from the search.

The first use of a model after an install takes seconds while macOS prepares it. A read older than one
second is therefore left to finish when the key comes up, or the model would never be ready.

Apple's text request returns nothing when it gets a `CVPixelBuffer` from the capture. Give it a `CGImage`.

## Choosing a whole thing

Pointing takes the whole thing under the pointer. Scrolling up takes what holds it, and scrolling down goes to
one part of the thing, then to paragraph, sentence, line and word. Two sources say where things are.

- **Pixels.** `shapes_in` fills areas of one color and finds plates, such as an event or a bubble. `Things.read` then
  groups a photo, a name, a time and a text into one message when several like it stand in a row.
- **The app's own list.** With the Accessibility permission, macOS tells Nick the role and box of each element.
  Nick never asks for the words. `AppText` in the gate refuses it. A window that floats above the others, such as a
  small video, hides what is behind it. A see-through window over the whole screen does not, because some apps keep one open all day.

The app's list also says which words are one text. Spacing cannot: a title above its text and two lines of one paragraph
can stand equally far apart. `flow` joins the text pieces an app reports when they read on, across links and bold words,
and gives every word to the piece whose box fits the words best. Pieces never join across list entries, table rows,
buttons or links side by side. A box that holds only a few words for its size is hidden behind something, so it is left
out. Words the app says nothing about stay as the spacing put them. A paragraph, sentence, line or word is
then taken from the nearest text, even on top of a picture or a card. `nick/flow_model_tests.blood` checks that no
answer from the apps brings a hidden detail back, loses a code or loses a word, in any order.

**Tables.** When an app lists rows and cells, `told` takes its word for them and drops the table found in the pixels on
the same spot. The first pick is the cell, one scroll up is the row, and the next is the whole table. A word Apple read
across a border is cut at the border. Words a menu draws over the table stay out of it, and a word read twice counts
once. Before this, scrolling to a word gave a cell and nothing gave a row of an app's table.

A private detail in a cell is hidden where its words stand. The whole cell is hidden when a word that any reading hid
would still show in the copied text. Counting the details was not enough: of two addresses in one cell, a later reading
could get one wrong, and the count still matched. That hole was also there for tables found in the pixels.

**Code.** An app reports code as many small pieces of text. `listing` calls them code when they start on an even grid, the
way letters of one width do. It then knows the width of a letter, so it can put the indents back. A few pieces that
share a row with a sentence are left to the sentence. An explanation beside the code has another font and stays out.

Apple's reader is weakest on code, because rows stand close and it expects words. Making code larger did not help. Pulling
the rows apart did. So `relook` cuts each row out, leaves two row heights of its own paper color between them, and reads
the sheet again. The two readings are then lined up letter by letter. A bracket or another mark beats a letter, and a word
that is as wide as its letters beats one that is not. Words keep the place of the first look. Private details are searched
in the merged text and in all the second look saw, also across two rows, because tests found addresses that only the
second look could read. Letters more than three places apart are never taken for the same one.

Both looks still confuse thin signs: `//` with `11`, `i8` with `18`, `[j]` with `ljl`. So `shape` looks at the ink. The
letter grid says where each sign stands. A slash leans, an i has a gap under its dot, and a bracket has two arms on one
side. Only a sign read as 1, l, I, i or a bar can change, and only when the row has as many inked places as signs. A
bracket also needs its partner in the row, or `LIMIT 1` becomes `LIM[T 1`. Doing
it word by word when the count is off was tried and gained nothing.

The second look costs 0.10 to 0.15 seconds on a page with code. It runs only in the close reading, after the glow
already works, so it delays nothing the person waits for.

A decorator such as `@app.get("/")` is not half an address. The price is that an address which breaks before its @ and is
followed directly by an opening bracket and a quote is not hidden.

Apple sometimes gives Cyrillic letters for Latin ones. A word is put back when it also holds a Latin letter, or when each
of its letters looks exactly like a Latin one. So `Москва` on an English page stays as it is.

`Things.choice` starts at the smallest box under the pointer and climbs while the next box still means one thing. It
stops at a list, a button or a solid plate. An empty slot in a ruled grid is not a thing. The first choice comes from pixels, and the app's answer joins when it
arrives. A choice stays put while the pointer rests, so a late answer never moves it.

**Parts.** One scroll down opens a thing into its parts, and moving the pointer goes from part to part. A part is a
picture, an icon, a button or one piece of text. `Page.passages` cuts text where the ink changes color, where a row
turns bolder or larger, where the app reports a separate text, and beside a lone sign such as a tick or an arrow. A
sentence, line or word picked after that stays inside its part, and any size below the whole stays inside the thing
when the thing holds text. A thing with fewer than two parts has no such level,
so the scroll goes on to the next smaller size. Colors decide inside a row and stroke width only between rows,
because the width of a short word is too noisy.

Things are copied row by row, in the direction each row reads. The search for private details runs once more on
the joined text, because a card number can be split between two pieces. Password fields can be picked by no size,
from inside or outside, and are hidden in every picture.

**Split private details.** A card number can sit half in one place and half in another. `Secrets.search_apart` joins
each piece of text with its nearest neighbor to the right, up to four in a row, and with the nearest one below. A
joined number must pass the card checksum. Below, one half must hold at least 8 digits, so a column of four-digit
numbers stays as it is. On 330 saved screens this hid nothing more than before.

An address or a card can also break over two lines of one paragraph. `Secrets.scan` joins the lines again when the
first half looks cut, for example when it ends in a sign or in half a name. On three made-up screens with such breaks, read
by the real reader, an older Nick let out 3 of 9 details on two of them. Now it is 0 of 9 on each. A detail that is
hidden in several places counts once in the message.

**Sleeping apps.** Chrome and Electron apps keep their list empty until someone asks. Nick asks when such an app comes
to the front, not at the freeze, because the answer takes 2 to 3 seconds. In a test page the median update stayed at
16 ms and the slowest went from 16 to between 22 and 26 ms. VS Code, Cursor and Windsurf are never asked, because they
switch to a mode for screen readers. They use pixels only.

## The session

`Idle` → `Capturing` → `Frozen` → `Idle`, with one side road. `Dragging` starts when a piece is pulled: the
screen goes live at once so other apps can take the drop.

The freeze starts when the right Option key goes down. Letting go does nothing, so a tap and a hold work the
same and no time limit has to tell them apart. These things end a freeze:

- Esc, or a second tap.
- Typing a letter while Option is still down. The person wanted `é`, not Nick.
- Switching to another app, sleep, or a change of displays. macOS also reports a change when every screen is still in
  the same place. Nick ignores that report.
- Sixty seconds without any input. That also limits how long a frozen frame lives.
- A capture that fails, or that macOS does not answer within 1.5 seconds.

The overlay takes clicks from the moment the key goes down, before the picture is ready. It takes the
keyboard after the first frozen frame, so nothing slows the freeze and typing cannot reach the app underneath.
Only then does it ask the apps for their layout. An app that is still answering holds the keyboard back, and the blood stood
still for 59 to 68 ms in the first freeze after a drag. Now that is 5 to 23 ms, and the answers come as early as before.
A hot key catches Esc until the freeze ends. Nick used to drop it as soon as it had the keyboard, and an Esc already
on its way was then lost, 2 times in 93. A letter typed in that first tenth of a second still reaches the app.
macOS sends arrow keys to a window as shortcuts and not as typing, so the overlay has to pass them on itself. The clock that
says when a key was last pressed is rounded down to half a second, so Nick compares it with that much slack.
Every session has a number, and a result carrying an old number is thrown away.

Reading finishes in two steps, `Words` and then `Everything`. A click before its item is found is kept, and
answered as soon as a step finds something there, or finds that nothing is. A drag that starts too early waits in the
same way. While the button is down, the piece lifts as soon as its text is ready. Letting go first cancels it.

`nick/session_model_tests.blood` describes the same session a second time, separately. `verify` visits all
of the more than 1,000 states it can reach, proves the promises, and replays every edge on the real `Session`.
Two limits: it covers up to three freezes, and it drives a pretend desktop. That macOS obeys the commands is not
proved. `tools/live.sh` samples it. The model also checks that every click gets an answer, that nothing is copied before
the search, and that a drag macOS refuses leaves no piece behind.

## Teaching itself

The first real user pressed Option, saw nothing, and gave up. Each silent moment now has a `Hint`, and VoiceOver
reads it aloud. Lines about where you are sit at the bottom of the screen. Answers to something you did
appear beside the pointer.

Nick's menu holds two choices that the study compares. They leave when the study has an answer.

| Choice | Options | Default |
|---|---|---|
| Show what I can grab | Only what I point at, a ripple of blood over everything, faint outlines that stay | Only what I point at |
| How much I grab | Scroll or arrow keys for a line, word, row or cell, or always the whole piece | Scroll |

The ripple was the default until the owner saw it as blood flooding the page. On a Wikipedia page it touched 43% of the
screen for 650 ms and ran over the headline. Now blood stays with the one item under the pointer unless someone picks the
ripple.

Blood sits outside what it marks. `CLEAR` pushes the drops away from the text, and `FILL` sets how many there are.
`bench band` measures where the band starts and ends, in points from the text.

| Band around a paragraph | Starts | Ends | Places where it touches the text |
|---|---|---|---|
| Before | -0.3 | 15.6 | 39.6% |
| Thinner | 3.2 | 16.3 | 1.0% |
| Lean, now | 3.7 | 12.3 | 0.1% |

Lean uses smaller drops, not fewer. With fewer drops the ring broke into beads and was still 86% as thick.

Less blood made a hanging drip tear a hole in the ring. `STAYS` keeps most drops in place, so only the outer ones
fall. A drip is therefore small.

The ripple is the same blood as the glow, sent to every outline for 650 ms. With Reduce Motion the blood takes
its place without flying, a piece follows the pointer without swinging, and outlines replace the ripple.

The timing log is off until someone turns it on. A `Note` has no text field, so it cannot carry what is on the
screen.

## Leaving nothing behind

Frames wait in a queue. One can still be waiting when Nick hides its windows and wipes them. If it is drawn after the
wipe, its blood stays in the hidden window and is there when the key is tapped again. In a small window that copies this
order, the old picture came back 15 times out of 15. `nick_draw_now` therefore draws nothing once Nick is off the screen.
A tap that comes while a dropped piece still fades wipes the glass before the new freeze. `Mac.held()` reports blood that
is still in a window, and the tests expect 0 after every way to leave.

## Tests and the native edge

There are three kinds of tests. A model test visits every order of events in a small world and is a proof of that world.
A property test draws its inputs from a seed, so it is only a sample. A contract test holds the edge to Apple's code.
The gate refuses a test of one hand-picked example, since it only shows that the example works.

Blood writes `nick/mac/native/edge.h` from its own declarations, and the native code includes it. If a parameter, an event
or a struct field differs, clang or swiftc refuses the build. Two parameters of the same type can still be swapped
without a word. After a change to a declaration in Blood, run `blood run bench.main -- edge` before you touch the
native code. The header has to match the native code for that command to build.

`nick/mac/desk_tests.blood` walks the real `Desk` through random keys, late pages, drags and answers from the apps, on
a still picture. After each step it compares the Mac's own state and the shown page with the session. It leaves out
one thing macOS never does, which is to deliver the picture of one freeze twice.

## Keeping one approval

macOS ties an approval to an app's identity. An ad hoc build has no owner, so its identity is the fingerprint of that
exact build. The next build is then a stranger, while System Settings still shows Nick switched on.

`tools/sign.sh` signs every build with one certificate, made on this Mac the first time. The key sits in a keychain of its
own in `~/Library/Application Support/Nick/signing`, outside the repo and outside the list of keychains macOS searches.
On macOS 26, `codesign` finds a key only in a listed keychain. So the script gives `codesign` a list of its own, kept in
the same folder, and your list stays as it is.
If the key is damaged, the build stops and keeps the last good app. `tools/build.sh` swaps a new app in only after it is
signed. If the folder is gone, the build makes a new key and says that Nick needs one more approval.

Every build uses the hardened runtime. Without it, another program could load its own code into Nick and use the approval.

| Way to sign | Next build keeps the approval | A stranger called `app.nick` is refused |
|---|---|---|
| Ad hoc, as before | No | Yes |
| Ad hoc, by name only | Yes | No |
| One certificate | Yes | Yes |

`tools/keeps_approval.sh` asks macOS's own checker both questions in the gate. It also tries a stranger that made its own
certificate with the same name, and refuses a build without the hardened runtime.

Keep one copy of Nick. macOS looks an app up by its name `app.nick`, so it can start an older copy instead. A copy built
before this change is a stranger again and says that it is not approved.

`Approval.step` decides what Nick does when it may not look. If the stored approval belongs to another identity, Nick
clears it once and asks. If the person said no to this same Nick, that answer stays. While it waits, Nick starts itself
as a short-lived helper every two seconds, because a running app can keep hearing the old answer. When the helper may
look, Nick opens again, at most once. Nick clears nothing when another program started it, since macOS then answers for
that program. `nick/approval_model_tests.blood` runs the real `Approval.step` through every order of installing two
builds, starting, quitting and switching. It proves that Nick asks once, never clears an approval that works, never
opens itself twice, and sees after one look when it is switched on. How macOS keeps its list is our own description
there, not a proof about macOS. Accessibility uses the same clearing when the person asks for it from the menu.

## What the prototypes showed

Measured on a MacBook Pro (Mac15,6, M3 Pro, 18 GB), macOS 27.2.1, one built-in display.

**Hold and release.** Tested in an app that was granted nothing, five holds each.

| Route | Down and up | Permission |
|---|---|---|
| `NSEvent` monitor for modifier keys | 5 of 5 | None |
| Reading the key state on a timer | 5 of 5 | None |
| Carbon hotkey, three-key combination | 5 of 5 | None |
| Carbon hotkey, right Option alone | 0 of 5, though registering succeeds | Does not work |
| Carbon hotkey, F18 alone | 5 of 5 with permissions, 0 of 5 without. Not explained | Unclear |
| Event tap | 5 of 5, but only tested with every permission granted | Not separated |

Use the monitor, with the timer behind it. Believe the event, not the key state at that moment. On a busy Mac the
event arrives after a short tap has ended, and Nick once missed 2 of 27 taps that way. Screen Recording is still needed to take the picture.

**Freeze speed**, key down to picture on glass.

| Route | Median | Slowest | Cost |
|---|---|---|---|
| Take one picture when the key goes down | 74 to 86 ms | 94 to 137 ms | Nothing while idle |
| Keep a screen recording running all day | 20 to 27 ms | 28 to 33 ms | Always recording, with the menu bar mark |

Use one picture. Proposed limits: median 100 ms, slowest 150 ms.

macOS's own capture is what limits this. Nick asks for the picture 2 to 3 ms after the key goes down and draws it about
6 ms after it arrives. These are the ways to take one picture, raced alone on the same screen.

| Call | Median | |
|---|---|---|
| `CGWindowListCreateImage` | 17 to 29 ms | Used first. Copying the picture costs about as much again |
| `captureSampleBufferWithFilter` | 57 to 85 ms | Used when the first one fails |
| `captureImageInRect` | 32 to 47 ms | It puts the mouse pointer into the picture |
| `captureScreenshotWithRect`, no pointer | 61 to 94 ms | It is no faster |
| One picture from `CGDisplayStream` | 41 ms on a busy Mac | It counts as a recording and cannot leave Nick's own windows out |

Apple took `CGWindowListCreateImage` out of the SDK and recommends ScreenCaptureKit. The system still has it, so Nick
looks it up while running. When it is gone, or gives a picture of another size, Nick takes the slower call. Both need the
same permission. Inside windows the two pictures are equal to the pixel. Around them the first one keeps the shadows
that are on the screen, and the slower one drops them.

Three live runs of each, in turn, on the same busy Mac with two screens, load 11 to 31. One old run was disturbed at the end.

| Key down to | Slow call | Fast call |
|---|---|---|
| Picture on glass, median | 117 ms | 88 ms |
| Picture on glass, slowest | 241 ms | 202 ms |
| The other screen drawn, median | 177 ms | 120 ms |

On a calmer Mac Nick drew the pointer's screen after 58 to 80 ms with the fast call and 90 to 109 ms with the slow one.
`prototypes/speed/watch.m` times any app from outside and adds its own delay. Its medians, a run each, were 101, 107, 111,
120, 135 and 144 ms with the fast call, and 141, 143, 154, 164 and 180 ms with the slow one. Live runs with
either call have frames over 40 ms. One is allowed. Of the last three runs one had one, one had two and one had four.

Once in about 300 freezes the fast call got stuck on the second screen, a DisplayLink one, for 11 seconds, and five
freezes in a row showed nothing. Why is not known. Nick now waits 0.4 seconds for it and then asks for the slow picture
too. In a build where the fast call was made to hang, every freeze came after 0.5 to 0.6 seconds.

**Several displays.** macOS takes pictures one after the other. Each of two screens took about 57 ms alone, and both
together 105 ms. Nick used to wait for all of them. Now it takes the screen under the pointer first, shows it, and
then takes the others. Every screen catches clicks from the start, before any picture exists. A picture that arrives after the
session has ended is dropped, and if a later one fails, the session ends.

| Two screens, one of them on DisplayLink | Median | Slowest |
|---|---|---|
| All screens at once, before | 142 ms | 206 ms |
| The screen with the pointer | 90 to 106 ms | 128 to 149 ms |
| The other screen, until it is drawn | 126 to 158 ms | 190 to 288 ms |

These come from one run before and four after, on a busy Mac. A DisplayLink screen never says when a frame
appeared, so its time stops when the frame is drawn. The first two freezes after Nick starts are slower, up to 432 ms on
the other screen, because the first picture wakes a service in macOS. A practice picture at launch would hide that.
Nick does not take one, because it would photograph the screen when nobody asked.

**Big screens.** Apple's text reader misses small text in a big picture. So a picture is read in overlapping tiles of at
most 2600 by 1640 pixels, all at once, and `nick/tile.blood` joins the lines again. A word cut by the edge of one tile
is taken from the tile that holds it whole. The 215 audit pictures, placed on a screen of 3024 by 1964, score like this.

| Held back pages | One picture | Tiles of 2600 by 1640 | Tiles of 2000 by 1300 |
|---|---|---|---|
| A row of prose | 94.0% | 94.7% | 94.0% |
| A single row | 79.8% | 82.6% | 78.5% |
| A sentence | 79.3% | 81.0% | 82.8% |
| A paragraph | 71.2% | 72.1% | 74.0% |
| A single thing | 61.0% | 67.1% | 59.1% |

At 2560 by 1600 one tile is enough, and the scores are the same as before. Smaller tiles made those worse.

The size does not matter much by itself. On 24 made-up screens and 54 tile sizes the reader now and then missed a
block at nearly every size. What helps is that the overlap is read two or more times. Tiles of 2720 by 1964 overlap less, and
let 3 of 9 private details through on one page.

Every tile waits for the same chip. So the screen with the pointer is read first and the others after it. Their text is
ready about 0.3 s later than when all screens were read at once in one piece.

**Grabbing does not wait for every screen.** Once any screen is read, whatever is on that screen can be grabbed. A click on a
screen that is not read yet waits for it. A grab is always built from the page of its own screen, so its private details are
hidden first. Two workers read, so a slow screen does not hold up another. A new tap drops the work the last freeze left,
and a reading that ends late never replaces a newer one. A click right after the freeze copied after 0.4 to 0.6 s on the
Mac's own screen, and after 1.2 s on one that is not sharp.

**Screens that are not sharp.** Text on them has half the pixels. Nick doubles the picture on the graphics chip before it
reads, does all its work on text at that size, and halves the places it found. What you grab still comes from the
original picture. When the pointer is on such a screen, doubling waits until every screen is frozen. Otherwise it slows
the freeze of the other screens by about 20 ms and drops frames. The text there is ready after about 390 ms instead of 340.

Thirty made-up pages that were not used while building this, with nine private details each:

| Size | Before, pages with nothing blurred | Before, copied in the clear | Now, blurred |
|---|---|---|---|
| Laptop, sharp | 2 of 30 | 0 of 270 | 270 of 270 |
| Monitor, not sharp | 21 of 30 | 8 of 270 | 270 of 270 |

**Addresses read wrong.** In one tile Apple read `jo-ann@a-b.example.com` as `jo-annda-p.example.com`, and always the same
way. Any line with a word that looks like a web address therefore gets a second look, all such lines in one picture. The
second reading counts only when it finds an address. One saved page in seven has such a line, and there it takes about
60 ms. An address whose first dot was read as a space is hidden too.

**Hidden stays hidden.** The first reading blurs a private detail in the frozen picture. The second reading then sees only
the blur, so it cannot find the detail again, and its wrong text used to replace the hidden one. A new reading of a screen
now keeps every place that an earlier one hid.

**Dragging out.** A drag works from the overlay, whether the overlay leaves or lets events through.

| Offered as | Native window | Chrome |
|---|---|---|
| Picture data and a promised file | Arrives | Refused |
| A real file, plus picture data | Arrives | Arrives |

Chrome only takes a real file. Slack, Discord and Figma share its engine, so they probably do too. macOS
asked for the file as soon as the drag began, even when the target wanted picture data. So the redacted
piece has to be written to a private temporary folder during a drag, then deleted.

**Text: the app's own text or pixels.** Share of characters wrong, spaces ignored.

| Screen | App's own text | Pixels, documents request | Pixels, text request | Live Text |
|---|---|---|---|---|
| Code, dark, 11 px, Chrome | 0% in 2 ms, after 2 s to switch on | 2.3% | 3.0% | 4.8% |
| Table in Chrome | Cells came back twice | not run | 0%, title aside | not run |
| Table in a PDF, Preview | 7.3% in 6 ms, mostly the title | not run | 11.1%, partly the title and page count | not run |
| Code in TextEdit | 0% in 1 ms, title aside | not run | not comparable | not run |

The app's own text also holds what is scrolled out
of sight, which is why TextEdit is not comparable. So: pixels decide what is there, and the app's text only
corrects it where the two nearly agree. Most pixel errors are curly braces. That is the first job of the
text slice.

**Cut-out.** Average error along the edge, against pictures whose true edge is known.

| Picture | Apple's mask, 14 to 16 ms | BiRefNet, 224 MB, 5.6 to 10 s on the processor |
|---|---|---|
| Shoe, six versions | 3.4 to 4.5% | 1.4 to 1.9% |
| Drawn head with fine hair, two versions | 14.4 to 14.9% | 7.7 to 8.3% |
| Chart on gray | 8.2% | 3.7% |
| Chart on white | Finds nothing | 4.2% |

Use Apple's mask. Add our own cutter for flat backgrounds, which covers charts and most shop pages. Vision's
person mask missed the drawn head. A refined version of Apple's mask was planned, but its filter never ran, so
there is no result for it.

**Whole things: pixels, the app's list, or both.** Share of points where the chosen box was right. Right means that
nine tenths of the two boxes overlap, or every edge is within 6 points.

| Method | Made-up app pages, 303 points | 106 public sites, tuned on | The same, held back |
|---|---|---|---|
| Before this work | 20% | 42.1% | 55.2% |
| Pixels | 97% | 46.1% | 57.9% |
| The app's list | 81% | 82.4% | 77.1% |
| Both | 99% | 79.6% | 79.2% |

Use both. The right answer for sites came from each page's own markup by a rule of ours, so the app's list has an
advantage there. The goal was 90%. The agent that wrote the code looked at 24 random misses and called about
8 of them really wrong. Nobody else has judged them yet. Items in lists and cards are the weak spot, at 35%. `prototypes/things` holds the script that marks the sites.

**Parts of a thing: one scroll away.** Share of parts reached with one scroll down.

| Method | Made-up app pages, 127 parts | 111 public sites, tuned on, 1,232 parts | The same, held back, 378 parts |
|---|---|---|---|
| Before this work | 61.4% | 46.3% | 44.7% |
| Pixels | 96.9% | 55.3% | 39.4% |
| The app's list | 81.1% | 64.9% | 83.9% |
| Both | 96.9% | 70.9% | 84.7% |

Use both. The parts of a site came from its markup, so the app's list has an advantage there too.

**Swift from Blood.** A small Swift library with a C interface returned a table with a comma, quotes and an
empty cell exactly.

**First run is slow.** The first recognition after installing took up to 32 s while macOS prepared its
models. Nick has to do this at launch and say so.

## How the build scores

`tools/screens.sh` checks made-up screens with known answers at five screen sizes and fails past a limit. Small windows
alone hid the trouble with big screens. `tools/live.sh` drives the
real app on the real screen and fails past a limit. It waits until the Mac is unlocked and idle, and stops
if someone moves the pointer. `tools/live.sh 600 1 2` waits at most 600 seconds, puts the pointer on the second screen and
adds two pretend screens. A pretend screen is made by macOS in software, so it says nothing about cables.

`tools/audit/run.sh` grabs from saved screens of public sites and compares with the text in the page, through the same
steps as the app. `shoot.mjs` takes the screens, `clean.py` drops pictures that Chrome tiled and rows nobody can see,
`read.sh` reads the screens, and `run.sh` gives code its second look and scores. `clean.py` needs `numpy` and `pillow`.
`tools/audit/drag.sh` films a hover and a drag.

```sh
node tools/audit/shoot.mjs tools/audit/unseen.txt build/audit/unseen 0 1 table,code
python3 tools/audit/clean.py build/audit/unseen
tools/audit/read.sh unseen
tools/audit/run.sh unseen now app
```

The last word of `shoot.mjs` also takes a screen of the first table and the first code on a page. The last word of `run.sh`
is `app` with the Accessibility permission, `pixels` without it, and `words` for the older score that skipped how the
app picks.

Nick was tuned on the sites in `sites.txt`, `exam.txt` and `grids.txt`. The sites in `unseen.txt` were chosen after the
code was frozen and scored once: 339 screens of 122 sites. Nothing was changed to raise this score, and the rules of the
score stayed as they were. Four rules in `listing` that gained nothing were deleted after it, and a review led to safer
hiding in cells and code. The same sites then gave the same score, and 93.6% for code. They have now been seen, so a later
change needs new ones.

| Grabbed from unseen sites, with Accessibility | Before | Now | Now, 95 times in 100 |
|---|---|---|---|
| A table cell, 552 on 21 sites | 62.9% | 99.1% | 98.0 to 100% |
| A table row, 218 on 20 sites | 15.6% | 100% | not known, no miss |
| A row of code, 1,371 on 70 sites | 39.1% | 93.3% | 89.1 to 96.8% |
| A paragraph, 1,085 on 111 sites | 94.7% | 94.7% | 91.0 to 97.4% |

The range counts sites and not rows, because rows of one page fail together. These are `Sampled`, not proved. The score
compares letters and digits and skips most signs, so a wrong bracket in code does not count. The pages come from
Chrome's own tree, not from the tree macOS hands Nick. Without the permission a paragraph is right about two times in
three, and tables and code gain nothing from this work.

Of the 92 rows of code that were missed, 33 hold signs Apple's reader does not know: drawn table lines, arrows, emoji
and other alphabets. The rest have many causes with a few rows each. Every one could be met with one more limit in
`listing`, and the next set of sites would bring others. So the work stopped there.

| What | Result |
|---|---|
| Private details that got out | 0 of 405 on made-up screens, 0 of 18 on scans |
| Code, seven tuned looks | 0% wrong characters on six, 1.2% on one |
| Code, three looks never tuned on | 0%, 1.3% and 4.3% |
| Code window on top of a crowded one, 24 screens never tuned on | 16 exact, the worst 5% wrong |
| Table cells, four tables at five screen sizes | 6 of 560 wrong, all misread by Apple |
| Shoe cut-outs, average edge error | 3.4 to 4.5% |
| Drawn head with fine hair, average edge error | 14.4 to 14.9% |

## Known limits

- Without the Accessibility permission, whole things and paragraphs on crowded web pages are right much less often.
- Code keeps the signs Apple reads wrong, such as `OL` for `0L`. Code that a page does not report as even text, or that
  holds drawn lines, can lose part of a row.
- A bold run that fills a whole line can be cut from its paragraph. Apps report it exactly like a title above its text.
- Without that permission, a part of a thing on a web page is reached with one scroll about half the time.
- A card number split into three or more far lines, or with other text between its halves, is not found.
- An address that breaks before the @ can keep its first half when that half is a plain word, such as `jane` above
  `smith@example.com`. The end of a domain can also stay when the part before the break already looks whole.
- Card numbers written with digits other than 0 to 9 are not found.
- When boxes from an app cut through a line of text, a scroll can still skip a word at the edge.
- A program that already runs as you can read Nick's signing key and pass as Nick. An Apple developer certificate would
  narrow that, and is also needed to give Nick to other people.
- Apple's text reader does not know Hebrew, so Nick finds nothing on Hebrew text.
- A menu whose entries wrap can lose the second row of an entry, and a tight list can merge into one paragraph. Joining
  rows that sit closer than their neighbors was tried without the app's list. It took paragraphs from 75.5% to 77.3%
  and single things from 67.7% to 65.7% on the tuned screens, which is more lost than won.
- When the disk is nearly full, Apple's text model cannot be built and Nick finds no text. It does not say why.
- A row of cards that Apple reports as a table is grabbed as a table.
- A paragraph pastes as one line, without the breaks the page put in.
- Two overlapping windows with the same background color are read as one. A visible change of color is what
  `wall` looks for, since a thin line also appears inside code editors.
- Apple's mask can take a shelf along with the shoe that stands on it.
- A code window on top of dense text of the same kind, on a screen that is not sharp, can come out half wrong.
- Apple's reader sometimes gives a Cyrillic letter that looks like a Latin one, mostly on screens that are not sharp.
- A bracket that both readings get wrong stays wrong when no matching bracket shows its shape.
- A cut-out from Apple's mask keeps a little background color between fine hairs.
- macOS draws a drag at about 72 frames a second on a 120 Hz screen.

- After a click the screen stays frozen until Esc. That is one more key press than a hold, and it lets you copy
  several things in a row.
- The overlay takes the keyboard, so a menu or popover that was open in the app underneath closes. It is still in
  the frozen picture.
- Leaving takes about 10 ms longer than it did with a held key, because the keyboard goes back to the app.
- Another app that records the screen can keep macOS from answering a capture. Nick then says that it could
  not freeze the screen.

## Not known yet

- How well whole things work in Calendar, Messages, Numbers and Mail. They hold private content, so they were not opened.
- How Nick does on a second screen that is wired to the Mac. The live test ran with a built-in screen, one on DisplayLink
  and pretend ones.
- Whether Slack, Figma and Messages take the drop. Slack and Figma are not installed on this Mac.
- What Numbers, Excel and Google Sheets do with a pasted table. The formats are tested, the apps are not.
- One stray click reached the test window in an early run. It has not happened again, and may have been a
  real click by the person using the Mac.
