# Appdeck

**Decrypt IPA files on your Mac.** Import an archive you already have, or choose an app or a specific build from the App Store. Appdeck runs ipadecrypt locally and saves a verified copy to the folder you choose.

[![Appdeck importing and inspecting an IPA on macOS](media/preview.webp)](media/walkthrough.mp4)

[Watch the walkthrough](media/walkthrough.mp4) · [Install and set up](docs/Guide.md) · [Open the gallery](docs/Gallery.md)

## Work with an IPA

1. **Import.** Drop an IPA onto Downloads or press **Command–O**. A local file can begin processing while a Store download is getting ready.
2. **Follow progress.** Each job has its own status. Preparing a Store download can take a few minutes. The progress bar shows received bytes and transfer speed as soon as the tool reports them.
3. **Inspect the result.** Saved IPAs show the app icon, name, version and supported devices when available. Select a row and press **Space** to open its inspector. The folder and Trash buttons act on that saved file.

![App icons, versions and file sizes in the saved IPA library](media/library.jpg)

## Choose a Store build

Open a product page to download the current release or choose an earlier build. Appdeck checks a historical export against its Store and build identifiers. You can also keep a watchlist, compare storefront prices and choose where future jobs save their files.

## Availability

Appdeck 1.0.0 runs on macOS 26 or later in English and German. I keep this repository for the product guide and media. The setup assistant can install or update ipadecrypt on your Mac. [Installation and first launch](docs/Guide.md)

## Credits and license

Appdeck uses **ipadecrypt** for IPA processing. I license my original documentation and product media under **CC BY-NC 4.0**. Third-party apps and artwork are credited separately. [ipadecrypt](https://github.com/londek/ipadecrypt) · [Sources and attribution](docs/Credits.md) · [License](LICENSE)
