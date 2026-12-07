# Appdeck

Browse the App Store on your Mac, choose a build, and save an IPA to a folder you control. Appdeck 1.0.0 is a native macOS app with English and German interfaces. The catalog, watchlist, regional price comparison, and local IPA inspector are available before sign-in.

[![Preview of the Appdeck walkthrough](design/screenshots/appdeck-preview.webp)](design/screenshots/appdeck.mp4)

[Watch the product walkthrough](design/screenshots/appdeck.mp4) · [Installation and user guide](docs/Guide.md) · [Screenshot gallery](docs/Gallery.md)

## Explore the Store

Open an app to see publisher screenshots, release notes, supported platforms, and related apps. Use the arrow keys to browse a screenshot gallery. Pinch or turn the mouse wheel to zoom. Escape brings you back to the product, then to the catalog.

Choose **Save to watchlist** to keep an app on this Mac. **Compare regions** looks up each storefront separately. The price history starts with the first price Appdeck observes locally. Each observation keeps its original currency.

![A product page with publisher screenshots and version selection](design/screenshots/product.jpg)

## Work with IPAs

Choose the current Store release or pick a historical build by its external build ID. For an older build, Appdeck checks the downloaded archive against the selected app and build before saving it. Historical availability depends on the Store and the account.

**Downloads** accepts local IPA files through drag and drop or Command–O. The queue retains each job’s destination and version across launches. A Store download shows its received bytes, total size, and measured transfer rate as ipadecrypt reports progress. Select a saved IPA and press Space to see its bundle ID, version, build, platforms, and extensions in Quick Look.

![An IPA's metadata in the native Quick Look panel](design/screenshots/inspector.jpg)

## Requirements

Appdeck requires macOS 26 or later. Its setup assistant checks the system-wide ipadecrypt installation and offers the appropriate official build for the Mac. Apple Account sign-in uses ipadecrypt’s own Store session. A complete existing session lets Appdeck skip the sign-in page. [Installation and setup](docs/Guide.md)

## Sources and credits

- IPA processing and Apple Account sign-in use **ipadecrypt**. [Upstream project](https://github.com/londek/ipadecrypt)
- Catalog information and publisher media come from Apple’s Store services. Icons, apps and screenshots belong to their respective publishers. [Apple Search API](https://performance-partners.apple.com/search-api)
- The historical-build lookup follows the service approach documented in **iPadn**. Appdeck queries the public Timbrd and Bilin version indexes using a numeric Store ID. [iPadn](https://github.com/mengangs/ipadn)
- Appdeck uses **Sparkle** for signed app updates and **ZIPFoundation** to read metadata in its separate archive-inspection process. [Sparkle](https://sparkle-project.org/) · [ZIPFoundation](https://github.com/weichsel/ZIPFoundation)
- The product walkthrough was recorded with **Cap**. The silent onboarding film uses generated artwork animated with **FFmpeg**. [Cap Studio](https://cap.so/docs/recording/studio-mode) · [FFmpeg](https://ffmpeg.org/)
