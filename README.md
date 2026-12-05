# Peridot

A Nostr bunker ([NIP-46](https://github.com/nostr-protocol/nips/blob/master/46.md)) for desktop and the web. Your apps ask Peridot to sign events and to encrypt or decrypt messages, and you decide what each of them may do before it gets an answer.

## Features

- **Rules for each app**: allow, reject or always ask, for a kind of event, its tags, its content, or the other party of an encryption. The narrowest rule decides; when rules disagree, rejecting wins over asking, which wins over allowing. A rule can start from a request, filled with its values.
- **Every request in sight**: the pending requests, the activity of each app, and for each answer the rule or the person who gave it.
- **Several accounts**: import a key (nsec, hex or ncryptsec), create one, or log in with a signer that keeps the key, such as a remote signer (NIP-46) or, on the web, a browser extension (NIP-07).
- **Two ways to connect an app**: a `bunker://` link to paste in the app, or the `nostrconnect://` link the app shows.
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

## Build from source

With the stable channel of Flutter:

```sh
flutter pub get
flutter run -d macos    # or linux, windows, chrome
flutter test
flutter test --platform chrome test/storage/indexed_db_app_storage_test.dart
```

On Linux, the build also needs `clang cmake ninja-build pkg-config libgtk-3-dev libx11-dev libxi-dev libstdc++-12-dev libsecret-1-dev`.

## Screenshots

![Settings](assets/images/settings.png)
![Application](assets/images/application.png)
![Request](assets/images/request.png)
