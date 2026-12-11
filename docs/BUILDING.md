# Building Appdeck

## Requirements

- A Mac with macOS 26 or later.
- Full Xcode 26 or later, including its macOS SDK, `actool`, command-line tools and Swift 6.2 or newer. Command Line Tools alone do not provide the icon build pipeline.
- Internet access for the pinned Swift Package Manager dependencies on the first build.

Open Xcode once to finish its normal first-launch setup, then choose your Xcode installation under **Xcode → Settings → Locations → Command Line Tools**. `xcode-select -p`, `xcodebuild -version` and `swift --version` should identify the selected installation. You can also set `DEVELOPER_DIR` to the `Contents/Developer` directory of the Xcode you want to use.

No Apple Account, ipadecrypt installation, connected device, signing certificate or private Sparkle key is required to build the app or run the offline tests.

## Clone, build and launch

```sh
git clone https://github.com/mattisklein/Appdeck.git
cd Appdeck
SIGN_IDENTITY=- ./build.sh
open ~/Applications/Appdeck.app
```

The included Icon Composer file generates `Resources/Assets.car` and `Resources/AppIcon.icns`. These generated files are intentionally ignored by Git. SwiftPM resolves the versions in `Package.resolved`. The app bundle includes Sparkle, ZIPFoundation’s resource bundle, the IPA inspection helper, localized resources, onboarding media and license notices.

`SIGN_IDENTITY=-` explicitly selects ad-hoc signing. Without that override, the script can use an available Apple Development certificate. These development builds are not notarized. See the [installation guide](Guide.md) for downloaded unsigned builds.

To keep a development build separate from an installed release:

```sh
APPDECK_INSTALL_DIR="$PWD/.local-apps" SIGN_IDENTITY=- ./build.sh --debug
open .local-apps/Appdeck.app
```

## Build options

| Option or environment variable | Purpose |
| --- | --- |
| `--debug` | Build the debug configuration instead of release |
| `--universal` | Include both arm64 and x86_64 in the app and helper |
| `--open` | Restart the installed app after the build |
| `APPDECK_BUILD_DIR` | Override the SwiftPM scratch directory; default is `~/Library/Developer/Appdeck/build` |
| `APPDECK_INSTALL_DIR` | Override the app destination; default is `~/Applications` |
| `APPDECK_BUILD_NUMBER` | Set a positive integer internal build number |
| `SIGN_IDENTITY` | Select `-`, an Apple Development identity, or a Developer ID Application identity |

## Tests

```sh
swift test
tools/grid-lint.sh
zsh -n build.sh tools/*.sh
```

CI also runs the suite with `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1` to catch interactive-process readers that could block Swift’s cooperative thread pool.

Offline tests use temporary directories, synthetic accounts, helper executables and simulated USB/SSH services. They do not need your real Apple credentials or device. The optional checks below make real external requests or contact a connected device:

```sh
APPDECK_LIVE_TEST=1 swift test
APPDECK_USB_TEST=1 swift test --filter DeviceSetupTests.connectedDeviceSSHServiceLive
```

The public-service check contacts Apple’s catalog and the official ipadecrypt release service. The USB check requires exactly one connected compatible device and probes its SSH configuration using the documented bootstrap login; it does not mint a key or modify device settings.

## Package a ZIP

```sh
tools/package-release.sh --local
```

This builds a universal app, creates `dist/Appdeck-<version>-macOS.zip`, extracts it again and validates the bundle’s signatures. The ZIP contains `Appdeck.app` directly. Packaging locally requires no distribution certificate or notarization account. For a notarized build, configure your own credentials and use `--notarize`:

```sh
SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)' NOTARY_PROFILE='your-notarytool-profile' tools/package-release.sh --notarize
```

These are placeholders, not credentials to copy from another developer. Keep signing certificates, passwords and exported keys outside the repository.

## Forks and app updates

Appdeck’s public `Info.plist.in` includes the upstream bundle identifier, GitHub appcast URL and Sparkle Ed25519 **public** key. This public key verifies releases; it cannot sign an update. The private key remains in the maintainer’s Keychain and is not part of this repository.

Before distributing a fork, give it its own `CFBundleIdentifier`, update `SUFeedURL` and `SUPublicEDKey`, and change the repository URL in `tools/prepare-appcast.sh`. Otherwise your fork will check the upstream Appdeck release channel. Generate and retain your own Sparkle signing identity using Sparkle’s `generate_keys` utility, then set `APPDECK_SIGNING_ACCOUNT` to that Keychain account when preparing an appcast. Do not copy or request the upstream private key.

Official update publishing uses:

```sh
tools/prepare-appcast.sh dist/Appdeck-<version>-macOS.zip
```

That command requires the matching private signing identity and verifies the generated enclosure signature. It is not part of a normal source build. GitHub CI only builds and tests; it does not publish releases or access signing secrets.
