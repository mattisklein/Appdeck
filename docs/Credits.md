# Sources and attribution

I built Appdeck as a native Mac App Store browser with direct IPA downloads and local decryption. These projects and services make its workflows possible.

| Component | Use in Appdeck |
| --- | --- |
| [ipadecrypt](https://github.com/londek/ipadecrypt) | IPA processing, Store sessions and system-wide tool updates |
| [Apple Search API](https://performance-partners.apple.com/search-api) | Store metadata, pricing and publisher artwork |
| [iPadn](https://github.com/mengangs/ipadn) | Reference for historical versions using the Timbrd and Bilin indexes |
| [Sparkle](https://sparkle-project.org/) | Signed Mac app updates |
| [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) | Local archive metadata inspection |
| [Cap](https://cap.so/) and [FFmpeg](https://ffmpeg.org/) | Product captures and video editing |

## Apps shown in the gallery

Store screenshots show public catalog listings and publisher artwork supplied by Apple. The library and inspector use public releases of [iSH](https://github.com/ish-app/ish), [Delta](https://github.com/rileytestut/Delta) and [UTM Remote](https://github.com/utmapp/UTM). [VLC](https://www.videolan.org/vlc/download-ios.html) appears in the queue. The app names, icons and publisher artwork belong to their respective owners. I used an isolated library for the captures. The Store and import progress shown together was staged for the walkthrough.

The opening composition for the welcome film was created with an image-generation model from real Appdeck screenshots. The interface close-ups use the original captures.

## Licenses and reuse

Appdeck’s original code, scripts, documentation and design assets are licensed under [MIT](../LICENSE). The previous CC BY-NC 4.0 permissions for original documentation and product media remain valid; MIT is an additional permission grant.

The MIT license does not relicense third-party software or publisher-owned artwork, app screenshots, names and trademarks visible in Store captures. Those retain their respective rights and licenses. Include the relevant attribution and third-party notices when redistributing a build. The build script bundles [software notices](../Resources/ThirdPartyNotices.txt) and Appdeck’s MIT license inside the app.
