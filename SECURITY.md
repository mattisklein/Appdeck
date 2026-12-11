# Security reports

Use this repository’s **Security → Report a vulnerability** option for a private report. If that option is unavailable, contact the maintainer through the [GitHub profile](https://github.com/mattisklein) to arrange a private channel before sharing sensitive details.

Do not include Apple Account passwords, two-factor codes, session cookies or tokens, device SSH passwords, private signing keys, account decryption keys, device identifiers or IPA payloads in public issues. Synthetic examples and a description of the affected version are preferred. Sanitize screenshots and logs before attaching them.

Appdeck handles local IPA files and invokes ipadecrypt for Store sessions and decryption. Please report issues involving untrusted archive parsing, credential handling, process boundaries, USB/SSH setup or update verification privately. The separate archive helper and signed update enclosure are relevant boundaries.

Fixes are normally made on `main` and included in a subsequent release. There is no guaranteed response time or paid bug bounty. Third-party components retain their own reporting channels; include the affected component and version when known.
