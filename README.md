# Peridot

A Nostr signer for desktop, the web and Android: a bunker ([NIP-46](https://github.com/nostr-protocol/nips/blob/master/46.md)) for your apps anywhere, and on Android a signer ([NIP-55](https://github.com/nostr-protocol/nips/blob/master/55.md)) for the apps of the device. Your apps ask Peridot to sign events and to encrypt or decrypt messages, and you decide what each of them may do before it gets an answer.

## Features

- **See what changes before you sign**: a new profile, follow list or any other replaceable event is compared with the version it replaces, so an app that would wipe your follows does not go unnoticed.
- **Rules for each app**: allow, reject or always ask, for a kind of event, its tags, its content, or the other party of an encryption. The narrowest rule decides; when rules disagree, rejecting wins over asking, which wins over allowing. A rule can start from a request, filled with its values, last for a while, and limit how many requests it allows.
- **Careful with new apps**: whatever a new app asks for, Peridot starts by asking you before it replaces your profile or your lists of follows and relays, deletes your events or reads your messages.
- **Every request in sight**: the pending requests, the activity of each app, and for each answer the rule or the person who gave it, or why it failed. Once Peridot has encrypted a text for an app, the log no longer keeps that text.
- **Several accounts**: import a key (nsec, hex or ncryptsec), create one, or log in with a signer that keeps the key, such as a remote signer (NIP-46), a browser extension on the web (NIP-07) or another signer app on Android (NIP-55).
- **Two ways to connect an app**: a `bunker://` link to paste in the app, or the `nostrconnect://` link the app shows, which Android can scan as a QR code. The apps of an Android device connect without a link.
- **Backups** of a key, encrypted with a password (NIP-49) or as an nsec.
- **In the background on desktop**: closing the window keeps Peridot in the system tray, it can start at login, and it notifies you of new requests.
- NIP-44 encryption, and NIP-04 for older apps, with a warning.
- In English, French, German, Spanish, Italian, Portuguese, Russian, Japanese, Chinese and Finnish.

## Usage

Download the latest version for macOS, Linux or Windows from the [releases](https://github.com/nogringo/peridot/releases), or open the [web app](https://peridot.uid.ovh). Peridot answers your apps only while it runs.

### Windows

The installer is not code-signed. If SmartScreen stops it, choose "More info", then "Run anyway".

### Linux

Closing the window keeps Peridot running in the system tray, so it can keep answering requests. When it starts at login, it starts there too, without a window. On GNOME the tray icon only shows with the [AppIndicator extension](https://extensions.gnome.org/extension/615/appindicator-support/) (Ubuntu ships it enabled). Without it, launch Peridot again to bring the window back, or turn off "Close to tray" in the settings.

### Web

The web app keeps your keys in the browser storage, which protects them less than the system keychain the desktop app uses. For an account you care about, use the desktop app, or log in with a browser extension or a remote signer so that the key never reaches Peridot.

### Android

There is no Android release yet: [build it from source](#build-from-source). Pick Peridot when an app of the device offers to log in with a signer app. Peridot answers these apps even when it is closed, and the apps connected with a link only while it is open.

The keys stay on the device: Android neither backs them up nor moves them to a new phone. Back up each account from Peridot.

## Build from source

With the stable channel of Flutter:

```sh
flutter pub get
flutter run -d macos    # or linux, windows, chrome, or the id of an Android device
flutter test
flutter test --platform chrome test/storage/indexed_db_app_storage_test.dart
```

On Linux, the build also needs `clang cmake ninja-build pkg-config libgtk-3-dev libx11-dev libxi-dev libstdc++-12-dev libsecret-1-dev`.

## Screenshots

![Request](assets/images/request.png)
![Application](assets/images/application.png)
![Settings](assets/images/settings.png)

## License

[MIT](LICENSE)
