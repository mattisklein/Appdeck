#!/bin/zsh
set -euo pipefail
here=${0:A:h}
config=release
architectures=()
launch=0
for option in "$@"; do
  case "$option" in
    --debug) config=debug ;;
    --universal) architectures=(--arch arm64 --arch x86_64) ;;
    --open) launch=1 ;;
    *) echo "Unknown option: $option" >&2; exit 2 ;;
  esac
done
scratch="${APPDECK_BUILD_DIR:-$HOME/Library/Developer/Appdeck/build}"
destination="${APPDECK_INSTALL_DIR:-$HOME/Applications}"
mkdir -p "$destination"
stage=$(mktemp -d "$destination/.appdeck-build.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
buildargs=(-c "$config" --package-path "$here" --scratch-path "$scratch" "${architectures[@]}")
swift build "${buildargs[@]}"
bin=$(swift build "${buildargs[@]}" --show-bin-path)
app="$stage/Appdeck.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Appdeck" "$bin/AppdeckInspector" "$app/Contents/MacOS/"
mkdir -p "$app/Contents/Frameworks"
sparkle=$(find "$scratch/artifacts/sparkle" -name Sparkle.framework -print -quit)
[[ -d "$sparkle" ]]
ditto "$sparkle" "$app/Contents/Frameworks/Sparkle.framework"
cp "$here"/Resources/Media/{ArchiveFilm.mp4,ArchivePoster.jpg,ArchiveFilm-de.mp4,ArchivePoster-de.jpg} "$app/Contents/Resources/"
for bundle in "$bin"/*.bundle(N); do ditto "$bundle" "$app/Contents/Resources/${bundle:t}"; done
number=${APPDECK_BUILD_NUMBER:-$(date -u +%Y%m%d%H%M%S)}
[[ "$number" == <1-> ]] || { echo "Use a positive integer build number." >&2; exit 2; }
sed "s/__BUILD__/$number/" "$here/Info.plist.in" > "$app/Contents/Info.plist"
car="$here/Resources/Assets.car"
if [[ ! -f "$car" || ! -f "$here/Resources/AppIcon.icns" || -n "$(find "$here/Icon/AppIcon.icon" -newer "$car" -print -quit)" ]]; then
  "$here/tools/make_icon.sh"
fi
cp -RX "$car" "$here/Resources/AppIcon.icns" "$here"/Resources/*.lproj "$app/Contents/Resources/"
cp "$here/Resources/ThirdPartyNotices.txt" "$app/Contents/Resources/"
cp "$here/LICENSE" "$app/Contents/Resources/AppdeckLicense.txt"
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p' | head -1)
fi
signargs=(--force --entitlements "$here/Appdeck.entitlements" --sign "${identity:--}")
# Ad-hoc builds have no team identity for library validation. Hardened runtime is for certificate builds.
[[ -z "$identity" || "$identity" == - ]] || signargs+=(--options runtime)
[[ "$identity" == "Developer ID Application:"* ]] && signargs+=(--timestamp)
xattr -cr "$app"
fw="$app/Contents/Frameworks/Sparkle.framework"
nested=(--force --sign "${identity:--}")
[[ -z "$identity" || "$identity" == - ]] || nested+=(--options runtime)
[[ "$identity" == "Developer ID Application:"* ]] && nested+=(--timestamp)
for leaf in "$fw"/Versions/Current/XPCServices/*.xpc "$fw"/Versions/Current/{Autoupdate,Updater.app}; do
  codesign "${nested[@]}" --preserve-metadata=entitlements "$leaf"
done
codesign "${nested[@]}" "$fw"
codesign "${nested[@]}" "$app/Contents/MacOS/AppdeckInspector"
codesign "${signargs[@]}" "$app"
codesign --verify --deep --strict "$app"
if [[ -e "$destination/Appdeck.app" ]]; then
  mv "$destination/Appdeck.app" "$stage/previous.app"
fi
if ! mv "$app" "$destination/Appdeck.app"; then
  [[ ! -d "$stage/previous.app" ]] || mv "$stage/previous.app" "$destination/Appdeck.app"
  exit 1
fi
echo "Installed $destination/Appdeck.app"
if (( launch )); then
  osascript -e 'if application id "local.appdeck.store" is running then tell application id "local.appdeck.store" to quit' 2>/dev/null || true
  # Launch Services can still see the quitting process after the Apple event returns.
  for attempt in {1..40}; do
    pgrep -x Appdeck >/dev/null || break
    sleep 0.1
  done
  open "$destination/Appdeck.app"
fi
