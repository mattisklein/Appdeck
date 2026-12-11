#!/bin/zsh
set -euo pipefail
root=${0:A:h:h}
mode=${1:---local}
case "$mode" in
  --local) ;;
  --notarize)
    [[ "${SIGN_IDENTITY:-}" == "Developer ID Application:"* && -n "${NOTARY_PROFILE:-}" ]] || { echo "Set SIGN_IDENTITY to a Developer ID Application identity and NOTARY_PROFILE to its notarytool profile." >&2; exit 1; } ;;
  *) echo "Usage: $0 [--local|--notarize]" >&2; exit 2 ;;
esac
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/volume"
SIGN_IDENTITY="${SIGN_IDENTITY:--}" APPDECK_INSTALL_DIR="$stage/volume" "$root/build.sh" --universal
app="$stage/volume/Appdeck.app"
for executable in Appdeck AppdeckInspector; do
  architectures=" $(lipo -archs "$app/Contents/MacOS/$executable") "
  [[ "$architectures" == *" arm64 "* && "$architectures" == *" x86_64 "* ]] || { echo "Both architectures are required for $executable." >&2; exit 1; }
done
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
if [[ "$mode" == --notarize ]]; then
  ditto -c -k --sequesterRsrc --keepParent "$app" "$stage/submission.zip"
  xcrun notarytool submit "$stage/submission.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
fi
archive="$stage/Appdeck-${version}-macOS.zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$archive"
# Check the distributed archive, including Sparkle symlinks, rather than only the original bundle.
ditto -x -k "$archive" "$stage/verified"
codesign --verify --deep --strict "$stage/verified/Appdeck.app"
mkdir -p "$root/dist"
target="$root/dist/${archive:t}"
mv -f "$archive" "$target"
echo "$target"
