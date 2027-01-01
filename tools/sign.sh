#!/bin/sh
set -e
app=$1
if [ -n "$NICK_DEVELOPER_ID" ]; then
  codesign -s "$NICK_DEVELOPER_ID" --timestamp -o runtime -f "$app"
  exit
fi
home=${NICK_SIGNING:-$HOME/Library/Application Support/Nick/signing}
around=$(dirname "$home")
if [ -d "$around" ]; then find "$around" -maxdepth 1 -type d -name 'half-made.*' -mmin +10 -exec rm -rf {} +; fi
if [ ! -d "$home" ]; then
  mkdir -p "$around"
  new=$(mktemp -d "$around/half-made.XXXXXX")
  trap 'rm -rf "$new"' EXIT
  trap 'exit 1' HUP INT TERM
  chmod 700 "$new"
  (
    umask 077
    /usr/bin/openssl rand -hex 24 >"$new/password"
    pass=$(cat "$new/password")
    printf '[req]\ndistinguished_name=dn\nx509_extensions=ext\nprompt=no\n[dn]\nCN=Nick, signed on this Mac\n[ext]\nbasicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\n' >"$new/request"
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$new/request" -keyout /dev/stdout -out /dev/stdout 2>/dev/null |
      /usr/bin/openssl pkcs12 -export -out "$new/both.p12" -passout "file:$new/password"
    security create-keychain -p "$pass" "$new/nick.keychain"
    security set-keychain-settings "$new/nick.keychain"
    security import "$new/both.p12" -k "$new/nick.keychain" -P "$pass" -T /usr/bin/codesign >/dev/null
    security set-key-partition-list -S apple-tool:,apple: -s -k "$pass" "$new/nick.keychain" >/dev/null 2>&1
    security find-identity -p codesigning "$new/nick.keychain" | awk '/[0-9A-F]{40}/ {print $2; exit}' >"$new/identity"
    rm -f "$new/both.p12" "$new/request"
    [ -s "$new/identity" ]
  )
  if mv -n "$new" "$home" 2>/dev/null && [ ! -d "$home/$(basename "$new")" ]; then
    echo "Made a new key to sign Nick with, in $home. Approve Nick once more in System Settings."
  fi
  rm -rf "$home/$(basename "$new")"
fi
mkdir -p "$home/Library/Preferences"
why=$({
  HOME=$home security list-keychains -d user -s "$home/nick.keychain" &&
    security unlock-keychain -p "$(cat "$home/password")" "$home/nick.keychain" &&
    HOME=$home codesign -s "$(cat "$home/identity")" --keychain "$home/nick.keychain" -o runtime -f "$app"
} 2>&1) || {
  echo "$why"
  echo "Nick could not be signed with $home. A new key means approving Nick again, so it is not replaced for you."
  exit 1
}
if codesign -d -r- "$app" 2>/dev/null | grep -q cdhash; then
  echo "This build has an identity of its own, so macOS would forget its approval."
  exit 1
fi
