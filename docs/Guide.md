# Install and use Appdeck

Appdeck is a native App Store browser for your Mac. Discover iPhone and iPad apps, choose a Store build and download and decrypt its IPA with ipadecrypt. You can also import an IPA you already have.

## Install on macOS

Appdeck 1.0.0 requires **macOS 26 or later** and supports Apple silicon and Intel Macs. Download **[Appdeck-1.0.0-macOS.zip](https://github.com/mattisklein/Appdeck/releases/download/v1.0.0/Appdeck-1.0.0-macOS.zip)** from the release assets. Double-click the ZIP, move **Appdeck.app** to **Applications**, and open it there. The GitHub “Source code” archives do not contain the Mac app.

### Allow the unsigned app on first launch

Version 1.0.0 has no Apple Developer ID signature and is not notarized by Apple. Its ad-hoc integrity signature permits execution on Apple silicon but does not identify a verified developer.

1. Try to launch Appdeck from Applications and dismiss the macOS warning.
2. Open **System Settings → Privacy & Security** and scroll to the security notice for Appdeck.
3. Choose **Open Anyway**, confirm and authenticate if requested, then open Appdeck again.

Only make this exception for a copy you trust from this repository’s Releases. You do not need to disable Gatekeeper globally. If macOS reports malware or a modified application, stop and download a fresh copy rather than overriding that warning. [Apple’s first-launch instructions](https://support.apple.com/en-us/102445)

For an optional download-integrity check, put the release’s `SHA256SUMS` file beside the ZIP, open Terminal in that folder and run:

```sh
shasum -a 256 -c SHA256SUMS
```

### Set up downloads and decryption

The setup assistant opens inside the main window. Choose **Browse First** to use the catalog without signing in. To return to setup later, choose **Store → Setup Assistant**.

1. If ipadecrypt is missing, choose **Check for Updates**, then **Install ipadecrypt**. Appdeck downloads the official binary, verifies its release digest and installs it system-wide. macOS can request administrator authorization for the install location.
2. Sign in with the Apple Account that owns your apps and enter its two-factor code if requested. Appdeck uses ipadecrypt’s local Store session and recognizes an existing sign-in. Your credentials are not sent to Appdeck’s developer.
3. Connect and unlock a jailbroken iPhone or iPad with an SSH service, SFTP support and an installed App Store app from the same Apple Account. This one-time step creates the account key used for decryption. If USB tools are missing, Appdeck installs them through [Homebrew](https://brew.sh/); install Homebrew first if it is not already available.
4. Appdeck chooses a single connected device automatically, or asks which one to use. It discovers the SSH port and opens the USB tunnel. Rootless and rootful OpenSSH configurations are supported. A changed bootstrap login can be entered in place; if no configuration is readable, enter the device’s SSH port in the assistant. Enter the SSH user and password for the detected service when prompted. Rootless OpenSSH commonly uses `mobile`; the bootstrap service can use a different login.
5. Keep the device connected until the assistant confirms that the account key is saved. Future downloads work without it. You can also choose **Paste key** or **Backup** to import an existing key for the same account.
6. Choose **Prefer to save elsewhere?** to pick your output folder. You can change it later under **Settings → Store → Download folder**.

A Store session and a local decryption key are separate requirements. Restarting ipadecrypt 0.9.0’s device assistant asks Apple to authenticate again. SSH-discovery retries within the same setup session preserve the Apple sign-in. If the device cannot start SFTP, install the OpenSSH SFTP server through the jailbreak’s package manager and try again.

## Decrypt a local IPA

Drop one or more files onto **Downloads** or choose **Import IPAs…**. Appdeck reads the archive metadata locally and writes the result to a new file. Your input stays in place. Local imports have a separate processing slot, so a Store download and a local import can run at the same time. Additional jobs of the same kind wait their turn.

## Download and decrypt a Store app

Open an app and choose **Download IPA**. To select a historical build, open **Choose a version**. A marketing version can correspond to several external build IDs. Availability depends on your storefront and account.

During **Preparing download…**, ipadecrypt may need several minutes before it reports the first bytes. The download starts automatically. Progress, size and speed belong to the individual job. **Pause queue** holds waiting jobs, and **Cancel** applies to the selected job. After relaunch, **Resume queue** continues waiting jobs with their original folder and build selection.

**Automatic** uses the Store package. The iOS and iPadOS selections check the device family in that package. A watch companion is an embedded app in a phone package. Standalone watchOS and tvOS selections take a local IPA.

## Inspect or remove a result

**Saved IPAs** reads your selected folder, including existing archives. Appdeck prefers embedded artwork. For a known Store item, verified Store artwork can supply a missing icon. Archives without usable artwork show their initial. Version, platform and file size appear when available.

Select an archive and press **Space** for Quick Look. Its inspector displays the bundle ID, version, build, minimum OS, supported devices and embedded extensions. Use the folder button to reveal the file in Finder. **Move to Trash** moves the saved copy to the macOS Trash, where Finder can restore it.

## Updates

**Settings → Download & decrypt** checks ipadecrypt’s official releases. **Appdeck → Check for Appdeck updates…** uses Sparkle. The release includes an Ed25519-signed ZIP enclosure and appcast feed so installed clients can check the GitHub release channel. The Sparkle update signature is separate from Apple Developer ID signing; version 1.0.0 remains unnotarized. [Sparkle publishing](https://sparkle-project.org/documentation/publishing/)

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| Command–O | Import IPAs |
| Space | Inspect a selected IPA |
| Escape | Close a preview or return from a product |
| Command–F | Search the Store |
| Command–1 through Command–4 | Discover, Top Charts, Downloads or Watchlist |
| Command–Comma | Open Settings |

[Back to Appdeck](../README.md) · [Gallery](Gallery.md)
