# Appdeck

[![Build and test](https://github.com/mattisklein/Appdeck/actions/workflows/ci.yml/badge.svg)](https://github.com/mattisklein/Appdeck/actions/workflows/ci.yml) [![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**Browse the App Store on your Mac. Download and decrypt IPAs directly.**

Appdeck is an open-source, native macOS browser for iPhone and iPad apps. Explore charts and categories, search the Store, open product pages and save decrypted IPA files with [ipadecrypt](https://github.com/londek/ipadecrypt). You can browse without signing in.

[**Download Appdeck 1.0.0**](https://github.com/mattisklein/Appdeck/releases/download/v1.0.0/Appdeck-1.0.0-macOS.zip) · [Release notes](https://github.com/mattisklein/Appdeck/releases/tag/v1.0.0) · [User guide](docs/Guide.md) · [Gallery](docs/Gallery.md)

![Appdeck browsing App Store collections and free apps on macOS](media/discover.jpg)

## Browse, download and decrypt

- **Explore the App Store.** Browse featured collections, free and paid charts, categories and publisher pages. Read descriptions, view screenshots and compare storefront prices.
- **Download IPAs.** Choose an app from your Apple Account and download and decrypt its IPA in the same window. Select an earlier build when one is available for your account and storefront.
- **Keep track of apps.** Save a watchlist, follow version changes and manage downloads with separate progress, speed and cancellation controls.
- **Work with local archives.** Import an existing IPA, inspect its metadata with Quick Look and organize saved files by app, version and supported devices.
- **Set up in the app.** The assistant installs ipadecrypt when needed, guides Apple Account sign-in and handles the one-time USB device setup.

![An App Store product page with screenshots, a version picker and Download IPA](media/product.jpg)

## Install Appdeck 1.0.0

Requires **macOS 26 or later**. The ZIP contains one universal **Appdeck.app** for **Apple silicon and Intel Macs**. The interface supports English and German.

1. Download **[Appdeck-1.0.0-macOS.zip](https://github.com/mattisklein/Appdeck/releases/download/v1.0.0/Appdeck-1.0.0-macOS.zip)** from Releases. Choose the Appdeck ZIP asset, rather than GitHub’s automatically generated source-code archives.
2. Double-click the ZIP in Finder, then move **Appdeck.app** into **Applications** before launching it.
3. Open Appdeck. **Version 1.0.0 is not signed with an Apple Developer ID and is not notarized.** macOS may block its first launch because Apple cannot verify the developer.
4. After the blocked launch, open **System Settings → Privacy & Security**, scroll to the security notice for Appdeck and click **Open Anyway**. Confirm and authenticate if macOS asks. This creates an exception for Appdeck; you do not need to turn off Gatekeeper globally. [Apple’s instructions](https://support.apple.com/en-us/102445)

The app has an ad-hoc integrity signature so its executables can run on Apple silicon. This is not an Apple Developer ID signature or Apple notarization. A SHA-256 checksum is included in the release assets as `SHA256SUMS`.

## First launch

Choose **Browse First** to explore the Store immediately. For downloads and decryption, complete the setup assistant:

1. Install ipadecrypt when prompted. Appdeck downloads the official release and checks its digest. macOS may ask for administrator authorization to install the tool system-wide.
2. Sign in with the Apple Account that owns the apps you want to download and complete two-factor authentication if requested.
3. For the one-time account key, connect and unlock a **jailbroken iPhone or iPad with SSH, SFTP support and an installed App Store app from that account**. Appdeck selects a single connected device, discovers its SSH port and opens the USB tunnel. Enter the device’s SSH login when prompted. Missing USB tools are installed through [Homebrew](https://brew.sh/), which must already be installed on the Mac. An existing account key can also be imported.
4. Once the key is saved, future downloads work without the device. Pick your download folder and open a product page to choose **Download IPA**.

Sign-in and decryption run locally through ipadecrypt. Appdeck does not send your Apple Account credentials to its developer. [Detailed setup and troubleshooting](docs/Guide.md)

## Build from source

Install **Xcode 26 or later** with Swift 6.2 or newer and select it as your active developer directory. A normal build needs no Apple Account, jailbroken device, signing certificate or private update key.

```sh
git clone https://github.com/mattisklein/Appdeck.git
cd Appdeck
SIGN_IDENTITY=- ./build.sh
swift test
```

The build resolves the pinned dependencies, generates the icon from the included Icon Composer sources, embeds the framework and archive helper, and installs an ad-hoc-signed app to `~/Applications/Appdeck.app`. Use `./build.sh --open` to launch it. Prefer a separate install directory if you already use the release build.

[Build, package and fork instructions](docs/BUILDING.md) · [Contributing](CONTRIBUTING.md) · [Report a security issue](SECURITY.md)

## Credits and license

Appdeck’s original source code, tests, build scripts, documentation and design assets are available under the **MIT license**, including use, modification and redistribution for commercial purposes. The original documentation and media were previously offered under CC BY-NC 4.0; this MIT permission is an additional grant and does not revoke earlier permissions.

Third-party software retains its own licenses. Publisher app artwork, screenshots, names and trademarks shown in App Store captures remain the property of their respective owners; the MIT grant covers only material owned by Appdeck’s maintainer. See [Third-party notices](Resources/ThirdPartyNotices.txt) and [Sources and attribution](docs/Credits.md).

Appdeck uses ipadecrypt for Store sessions, IPA downloads and decryption, Sparkle for app updates, and ZIPFoundation for archive inspection. ipadecrypt is installed separately from its official releases. App availability depends on your account and storefront. Appdeck is independent and is not affiliated with Apple.
