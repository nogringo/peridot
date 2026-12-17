# Changelog

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions up to 1.7.0 are on the [releases page](https://github.com/nogringo/peridot/releases).

## [1.10.0] - 2026-12-17

### Changed

- **Adding an app**: each way to connect says when to use it. The bunker link fits on one line, with buttons to copy it and to show its QR code, and the page says it is waiting for the app. A `nostrconnect://` link that cannot be read now shows an error instead of leaving Connect greyed out. With a single account, the step to choose it is gone, and the steps you passed show a check.

### Fixed

- An app you were adding, with a `nostrconnect://` link or a bunker url, got an error for each request it sent before you finished, so its login failed even though you refused nothing. Its requests now wait until you finish, then your rules answer them.
- An app added with a `bunker://` link reached the last step with no name, no logo and only "Get public key". Peridot now fills in the name, picture and permissions the app sends, with the risky ones set to ask, as for a `nostrconnect://` link.

## [1.9.0] - 2026-12-14

### Added

- **Expired requests**: a request from an app on another device that is still pending after 5 minutes shows as expired, in the lists and on its page, since the app has probably stopped waiting. A button at the top of the requests rejects them all at once.
- The lists name the other party of an encryption or a decryption, such as "Decrypt (NIP-44) with Alice".

### Changed

- The conditions of a rule line up in two columns, in the list and in the editor. The editor shows the whole value of a tag, on up to 6 lines, and fills the chosen action with its color.
- The themed icon on Android shows the facets of the gem instead of a flat ring.

### Fixed

- Kind 24242 showed as "Blobs stored on mediaservers" instead of "Blossom authorization", and kind 3063 (a software asset) as "Event kind 3063".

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

[1.10.0]: https://github.com/nogringo/peridot/compare/v1.9.0...v1.10.0
[1.9.0]: https://github.com/nogringo/peridot/compare/v1.8.0...v1.9.0
[1.8.0]: https://github.com/nogringo/peridot/compare/v1.7.0...v1.8.0
