#!/bin/sh
set -e
cd "$(dirname "$0")/.."
pin=$(sed -n 's/.*toolchain: "\(.*\)".*/\1/p' workspace.blood)
if [ "$(uname -sm)" != "Darwin arm64" ]; then
  echo "Nick needs a Mac with Apple silicon." >&2
  exit 1
fi
if ! xcrun -f swiftc >/dev/null 2>&1; then
  echo "Install Xcode first, then run this again." >&2
  exit 1
fi
if ! "$HOME/.blood/bin/blood" --version 2>/dev/null | grep -q "^blood $pin "; then
  curl -fsSL https://blood-lang.org/install.sh | sh -s -- --version "$pin"
fi
"$HOME/.blood/bin/blood" --version | grep "^blood $pin "
if ! command -v blood >/dev/null; then
  echo "Now run: export PATH=\"\$HOME/.blood/bin:\$PATH\""
fi
