# Install and use Appdeck

Appdeck decrypts IPA archives on your Mac and writes a new file to your chosen folder. You can start with a local IPA or an app from your Apple Account.

## Install on macOS

Use macOS 26 or later. If you have an Appdeck disk image, open it in Finder, drag Appdeck into Applications, eject the disk image and launch Appdeck. I publish the guide and media in this repository. An installer and a live app-update feed are separate releases.

The setup assistant opens inside the main window. To return to it later, choose **Store → Setup Assistant**.

1. Click **Continue** on the welcome page. If ipadecrypt is missing, choose **Check for Updates**, then **Install ipadecrypt**. Appdeck downloads the official binary, verifies its release digest and installs it system-wide. macOS can request administrator authorization for the install location.
2. Sign in with the Apple Account that owns your apps. The password field appears below the email field. Appdeck uses ipadecrypt’s local Store session and recognizes an existing sign-in. I do not receive your account credentials.
3. Check the setup status. A Store session and a local decryption credential are separate requirements. Restarting ipadecrypt 0.9.0’s device assistant asks Apple to authenticate again.
4. Choose **Prefer to save elsewhere?** to pick your output folder. You can change it later under **Settings → Store → Download folder**.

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

**Settings → Download & decrypt** checks ipadecrypt’s official releases. **Appdeck → Check for Appdeck updates…** uses Sparkle. Once I provide a signed package and reachable feed, installed clients can receive Appdeck updates. [Sparkle publishing](https://sparkle-project.org/documentation/publishing/)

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
