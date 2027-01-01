# Releasing Nick

People download `Nick.dmg` from GitHub. You make it on your own Mac, so the signing key never leaves it.

## Make a release

1. Raise `CFBundleShortVersionString` in `apps/nick-app/Info.plist`. This is the only place that holds the version.
2. Merge that to `main`, then run `git switch main && git pull`.
3. Run `tools/release.sh`. It runs every check, builds the app, packs it and makes a draft release on GitHub.
4. Download the DMG from the draft, install it, and freeze and grab once.
5. Press **Publish release**. The link in the README always leads to the newest published release.

The script stops if something is not committed, if you are not on GitHub's `main`, or if the version exists already.

## Let Apple check it

Without this, macOS blocks Nick until the person presses **Open Anyway**. You need it once.

1. Join the [Apple Developer Program](https://developer.apple.com/programs/). It costs $99 a year.
2. In Xcode, open **Settings**, **Accounts**, **Manage Certificates**, and add a **Developer ID Application** certificate.
3. Make an app-specific password at [account.apple.com](https://account.apple.com), then run
   `xcrun notarytool store-credentials nick`. It asks for your Apple ID, team and that password, and keeps them in your
   keychain under the name `nick`.

`tools/release.sh` finds the certificate by itself. It then signs with it, sends the DMG to Apple, waits for the answer
and attaches it. The DMG holds only the app, and nothing from your screen. Afterwards, remove the **Open Anyway** step
from the README.

The first release with that certificate has a new identity. Everyone has to approve Screen Recording once more, and you
do too. Joining before the first release avoids that.

## Keep the key

Until then, releases are signed with the key in `~/Library/Application Support/Nick/signing`. Back that folder up
somewhere private. If it is lost, the next release is a stranger to macOS and everyone has to approve Nick again.

## Why it works this way

GitHub could build the releases too. It would need the key as a secret, and a second workflow to look after. A script on
one Mac needs neither. The cost is that people have to trust that the DMG was built from the tagged commit.

There is no ZIP, because it would be a second file with the same app. The DMG also shows where to drag it.

`tools/pack.sh` opens every DMG it makes. It refuses one with a broken signature, a path from this Mac, or a library that
does not come with macOS. On GitHub, `tools/opens.sh` installs the DMG on macOS 26 and waits until Nick is ready. The
Apple route has not run yet, because this needs the certificate.
