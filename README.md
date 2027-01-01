<img src="assets/icon.png" width="128" height="128" alt="">

# Nick

Tap a key and your Mac's screen freezes. Point at anything on it, and take it.

![Nick holding a paragraph on a frozen web page](assets/nick.png)

Nick reads what is on the screen, so it also works where you cannot select anything: a paused video, a
picture, a scan, a video call. It is written in [Blood](https://github.com/anomalyco/blood).

> [!NOTE]
> Nick is an early version. Apple has not checked it yet, so macOS asks you to allow it once.

## Use it

1. Tap the right Option key. The screen freezes, and blood runs around whatever you point at.
2. Click to copy it, or drag it into another app.
3. Scroll down for a smaller part, such as a line or a word. Scroll up for more.
4. Press Esc to leave.

## What you can take

- **Text and code** as text. Code keeps its line breaks and indentation.
- **Tables** as rows and columns that a spreadsheet understands.
- **Objects**, such as a shoe in a photo, cut out without the background.
- **Whole things**, such as an event, a message or a card, and the parts inside them.

## Private by design

- Nothing on your screen leaves your Mac. Nick makes no network requests.
- The frozen picture stays in memory and is gone when you leave. A piece you drag is a temporary file until you
  drop it.
- Emails and card numbers are replaced before you copy or drag, in the picture and in the text.

> [!WARNING]
> Nick can miss a private detail, for example a card number split over three far lines. Look at what you
> took before you share it.

## Install it

You need a Mac with Apple silicon and macOS 26 or later.

1. Download [Nick.dmg](https://github.com/Dolevkle/nick/releases/latest/download/Nick.dmg) and open it.
2. Drag Nick to Applications, then open it from there.
3. macOS blocks it the first time, because Apple has not checked Nick yet. Open **System Settings**, **Privacy &
   Security**, scroll down and press **Open Anyway**.
4. Allow Screen Recording when macOS asks. Nick needs it to take the picture.

To remove Nick, quit it from its menu and drag it to the Trash.

## Build it yourself

You also need Xcode.

```sh
tools/setup.sh
tools/build.sh
open build/Nick.app
```

The first command installs the version of Blood that Nick is built with. macOS asks for Screen Recording the
first time. The Accessibility permission is optional, and Nick finds whole things more often with it.

## Known limits

- Speed was measured on one Mac, a MacBook Pro with an M3 Pro.
- Crowded web pages are the weak spot. [docs/design.md](docs/design.md) lists what goes wrong, with numbers.

## Work on it

`blood run gate.main` runs every check. [AGENTS.md](AGENTS.md) says where things go, for people and for
agents. [docs/design.md](docs/design.md) explains why the code has this shape. To report a security problem,
see [SECURITY.md](SECURITY.md).

[MIT](LICENSE). The blood is adapted from the Blood website, see [THIRD-PARTY.md](THIRD-PARTY.md).
