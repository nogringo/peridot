# Changelog

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions up to 1.7.0 are on the [releases page](https://github.com/nogringo/peridot/releases).

## [1.8.0] - 2026-12-07

### Added

- **In the background on Android**: Peridot stays connected to the apps of your other devices when you close it, and starts with the phone. It shows a permanent notification while such an app is enabled. To turn this off, use "Run in the background" in the settings.
- **Lock**: on Android, macOS and Windows, Peridot can ask for your fingerprint, your face or the password of the device before it opens or copies a key. Your rules still answer your apps while it is locked.
- **Full backup**: save your accounts, apps and rules in one file encrypted with a password, and restore it on any system.
- **`nostrconnect://` links**: opening one on Android, macOS, Windows or Linux shows the app in Peridot, which connects it once you accept.
- **QR code for remote signers**: scan it with the signer that keeps your key, instead of pasting a link.
- The rule editor says how many pending requests the rule answers right away.

### Changed

- Each app has a single notification for its pending requests, instead of one per request. Tap it to open the request, or the page of the app when there are several.
- The link to a remote signer no longer expires after 10 minutes: it works as long as its page is open.
- Peridot follows a remote signer when it moves to other relays.

### Fixed

- Opening a request over another one still showed the first one, and Allow answered that one.
- After a failed or cancelled login with a remote signer, the page kept a link that no longer worked.
- Twelve kinds of events had the wrong name. For example, closing a Git issue showed as "Status delete".
- In Russian, counts such as 21 or 31 showed as 1.

### Security

- Peridot now asks you before a new app replaces your mute list, the relays where you receive your messages, your nutzap settings or your Cashu wallet. These were allowed when the app asked for them as it connected. Apps that are already connected keep their rules, so review them.

[1.8.0]: https://github.com/nogringo/peridot/compare/v1.7.0...v1.8.0
