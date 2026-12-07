# Appdeck for Mac

## Install Appdeck

Use a copy of the Appdeck disk image provided by the release owner. Open the DMG in Finder, drag Appdeck to **Applications**, eject the image, and open Appdeck. The private product repository contains the guide and media. The install package is distributed separately.

Appdeck 1.0.0 requires macOS 26 or later. The local development build installs in your user Applications folder. Public distribution requires a Developer ID–signed, notarized package.

## First launch

The setup assistant opens inside the app window. Use **Browse First** to explore the Store at any time before setup is finished. To return, choose **Store → Setup Assistant**.

1. **Download and decrypt IPAs** shows whether ipadecrypt is installed. Appdeck can download its official build, check the SHA-256 digest and executable version, and install it system-wide. macOS may request administrator authorization for the installation location.
2. **Your Apple Account** uses the account that owns your apps. The password field appears below the email, followed by a verification field if Apple requires one. The local ipadecrypt process handles authentication. Appdeck’s developer receives no sign-in details.
3. **Account key** shows whether the local ipadecrypt setup is ready for IPA processing. The Store session and local decryption credential are separate. A completed Store sign-in can therefore appear alongside an unfinished setup.
4. **Ready for downloads** shows the destination. Choose **Prefer to save elsewhere?** to pick another folder, then choose **Discover Apps**.

Appdeck and the standard CLI use the same local ipadecrypt account directory. A saved Store session lets Appdeck skip its account page. If you explicitly restart ipadecrypt’s setup assistant, version 0.9.0 authenticates with Apple again. The saved account name comes from ipadecrypt when Apple supplies it. With Contacts permission, a matching My Card can provide a photo.

## Choose a package

Open a product page and select **Download IPA**. **Choose a version** lists available historical build IDs. An app with an identical marketing version can still have multiple builds. Appdeck verifies the product and build IDs against the resulting archive.

**Automatic** uses the Store package. **iOS** and **iPadOS** verify the device family of the package the Store supplies. A universal archive can support both. **watchOS · companion app** preserves and checks a Watch app embedded in the phone package. Standalone watchOS and tvOS packages use a local IPA. These choices reflect the package inputs available in ipadecrypt 0.9.0.

## Downloads and storage

Choose **Settings → Store → Download folder** to change where new jobs save files. Jobs already in the queue keep the folder selected when they were added. Local imports leave the source file available and write the result under a new name. Appdeck checks free space on the needed volumes and checks it again as a Store download reports its size.

Choose **Pause queue** to hold waiting jobs. The active job finishes. **Resume queue** continues waiting jobs, including those restored after a quit. A failed job can be retried individually. A matching Store account is required to resume a Store download.

Select an IPA in Downloads and press **Space** for Quick Look. The preview reads its embedded metadata locally. The Finder button reveals the original file.

## Updates

**Settings → Download & decrypt** checks ipadecrypt against its official GitHub releases. **Appdeck → Check for Appdeck updates…** and **Settings → App updates** use Appdeck’s signed Sparkle feed. Automatic checks and downloads can be enabled independently in Settings as supported by Sparkle.

An update is available to installed clients once the release owner provides a reachable feed and signed package. The private documentation repository does not serve install packages or an update feed. [Sparkle update publishing](https://sparkle-project.org/documentation/publishing/)

## Keyboard and privacy

| Shortcut | Action |
| --- | --- |
| Command–F | Search the Store |
| Command–1 through Command–4 | Discover, Top Charts, Downloads, Watchlist |
| Command–O | Import local IPAs |
| Space | Inspect a selected IPA |
| Escape | Close the screenshot viewer or return from a product |
| Command–Comma | Settings |

Appdeck stores the watchlist, local price observations and queue in the user’s Application Support folder. IPA exports go to the selected folder. Apple Account data remains in ipadecrypt’s local configuration. Regional price and historical version lookups use public Store IDs.
