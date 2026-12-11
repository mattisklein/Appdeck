# Contributing to Appdeck

Bug reports, usability feedback and focused pull requests are welcome. Read the [build instructions](docs/BUILDING.md) before changing the app.

## Project layout

- `Sources/Appdeck`: SwiftUI/AppKit interface and application state.
- `Sources/AppdeckKit`: catalog access, local archives, Store sessions, USB/SSH setup and transfers.
- `Sources/AppdeckInspector`: separate process for untrusted IPA metadata inspection.
- `Tests/AppdeckKitTests`: offline tests and opt-in integration checks.
- `Resources`: English/German localization, onboarding media and bundled license notices.
- `Icon`: editable Icon Composer sources. Generated icon files are not tracked.
- `tools`: icon, spacing, packaging and appcast helpers.

## Changes and validation

1. Keep changes focused and explain the user-visible problem.
2. Add English and German strings when introducing interface text.
3. Run `swift test`, `tools/grid-lint.sh` and `SIGN_IDENTITY=- ./build.sh` as relevant to the change.
4. Check changed screens in light and dark mode and at a compact window size.
5. Add a regression test when changing account, archive, device or transfer behavior.
6. Describe the change and its validation in the pull request.

Use synthetic accounts and a separate temporary output folder for testing and screenshots. Do not commit Apple Account credentials, session tokens, device identifiers, decryption keys, signing keys, downloaded IPAs or real account screenshots. The optional live tests require separate opt-in; do not make real account/device access a default CI requirement.

By contributing original code or documentation, you agree to license it under the repository’s MIT license. Keep third-party attribution intact and identify any new dependencies and licenses in your pull request.

For sensitive reports, follow [SECURITY.md](SECURITY.md) rather than posting credentials or exploit details in a public issue.
