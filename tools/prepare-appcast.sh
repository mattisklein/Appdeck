#!/bin/zsh
set -euo pipefail

root=${0:A:h:h}
archive=${1:A}
[[ -f "$archive" && ${archive:t} == Appdeck-*-macOS.zip ]] || { echo "Pass the packaged Appdeck ZIP." >&2; exit 2; }
version=${${archive:t}#Appdeck-}
version=${version%-macOS.zip}
[[ "$version" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || { echo "Invalid release version." >&2; exit 2; }
scratch="${APPDECK_BUILD_DIR:-$HOME/Library/Developer/Appdeck/build}"
bin="$scratch/artifacts/sparkle/Sparkle/bin"
signer="${APPDECK_SIGNING_ACCOUNT:-Appdeck-Release}"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

expected=$(/usr/libexec/PlistBuddy -c 'Print SUPublicEDKey' "$root/Info.plist.in")
actual=$("$bin/generate_keys" --account "$signer" -p)
[[ "$expected" == "$actual" ]] || { echo "This identity does not match the app's public update key." >&2; exit 1; }
cp "$archive" "$stage/"
prefix="https://github.com/mattisklein/Appdeck/releases/download/v$version/"
"$bin/generate_appcast" --account "$signer" --download-url-prefix "$prefix" "$stage"
feed="$stage/appcast.xml"
enclosure=$(/usr/bin/xmllint --xpath 'string(//item/enclosure/@url)' "$feed")
signature=$(/usr/bin/xmllint --xpath 'string(//item/enclosure/@*[local-name()="edSignature"])' "$feed")
length=$(/usr/bin/xmllint --xpath 'string(//item/enclosure/@length)' "$feed")
[[ "$enclosure" == "$prefix${archive:t}" && -n "$signature" && "$length" == "$(stat -f %z "$archive")" ]]
/usr/bin/swift - "$archive" "$expected" "$signature" <<'SWIFT'
import CryptoKit
import Foundation
let args = CommandLine.arguments
guard args.count == 4, let publicKey = Data(base64Encoded: args[2]),
  let signature = Data(base64Encoded: args[3]) else { exit(1) }
let key = try Curve25519.Signing.PublicKey(rawRepresentation: publicKey)
let bytes = try Data(contentsOf: URL(fileURLWithPath: args[1]), options: .mappedIfSafe)
guard key.isValidSignature(signature, for: bytes) else { exit(1) }
SWIFT
cp "$feed" "${archive:h}/appcast.xml"
echo "${archive:h}/appcast.xml"
