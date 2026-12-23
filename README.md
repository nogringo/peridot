# Peridot

Peridot keeps your Nostr keys, so your apps do not have to. They ask it to sign events and to encrypt or decrypt messages, and you decide what each of them may do.

It runs on macOS, Linux, Windows, the web and Android. Apps reach it from anywhere as a bunker ([NIP-46](https://openspecs.uid.ovh/spec/npub19vumfllx9yeal9cwrymxcgkpuzf0j5lc8l876a2wpuzdtga5t8usdm3xgr/nip-46)), and the apps of an Android device can also use it directly ([NIP-55](https://openspecs.uid.ovh/spec/npub19vumfllx9yeal9cwrymxcgkpuzf0j5lc8l876a2wpuzdtga5t8usdm3xgr/nip-55)).

![A request to sign a follow list, which adds 1 follow and removes 3](assets/images/request.png)

## Features

- **See what changes before you sign**: a new profile, follow list or any other replaceable event is compared with the version it replaces, so an app that would wipe your follows does not go unnoticed.
- **Rules for each app**: allow, reject or always ask, by kind of event, tags, content or the other party of an encryption. A rule can expire, or limit how many requests it allows.
- **Careful with new apps**: until you decide otherwise, Peridot asks you about everything a new app requests, except to get your public key and to encrypt.
- **A log of every request**: what each app asked for, and which rule or person answered. The log drops the text of a message once it is encrypted.
- **Several accounts**: create a key, import one (nsec, hex or ncryptsec), or log in with a signer that keeps it: a remote signer, a browser extension on the web ([NIP-07](https://openspecs.uid.ovh/spec/npub19vumfllx9yeal9cwrymxcgkpuzf0j5lc8l876a2wpuzdtga5t8usdm3xgr/nip-07)) or another signer app on Android.
- **A lock**: on Android, macOS and Windows, Peridot can ask for your fingerprint, your face or the password of the device before it opens or copies a key. Your rules still answer your apps while it is locked.
- **Backups**: your accounts, apps and rules in one file encrypted with a password, to restore on any system. You can also back up a single key, encrypted with a password ([NIP-49](https://openspecs.uid.ovh/spec/npub19vumfllx9yeal9cwrymxcgkpuzf0j5lc8l876a2wpuzdtga5t8usdm3xgr/nip-49)) or as an nsec.
- **In the background**: Peridot notifies you of new requests even when it is closed. On desktop, it stays in the system tray and can start at login. On Android, it stays connected while an app uses it as a bunker, and starts with the phone.
- **Encryption** with [NIP-44](https://openspecs.uid.ovh/spec/npub19vumfllx9yeal9cwrymxcgkpuzf0j5lc8l876a2wpuzdtga5t8usdm3xgr/nip-44), and with [NIP-04](https://openspecs.uid.ovh/spec/npub19vumfllx9yeal9cwrymxcgkpuzf0j5lc8l876a2wpuzdtga5t8usdm3xgr/nip-04) for older apps, with a warning.
- **Ten languages**: English, French, German, Spanish, Italian, Portuguese, Russian, Japanese, Chinese and Finnish.

![The page of an app, with its pending request, its account and its rules](assets/images/application.png)

## Install

Download the [latest release](https://github.com/nogringo/peridot/releases/latest), or open the [web app](https://peridot.uid.ovh).

| System | File |
| --- | --- |
| macOS | `.dmg` |
| Windows | `setup.exe`, or the portable `.zip` |
| Linux (x64) | `.deb`, `.AppImage` or `.tar.gz` |
| Android (arm64) | [Zapstore](https://zapstore.dev/apps/io.github.nogringo.peridot), or the `.apk` |

**Windows**: the installer is not code-signed. If SmartScreen stops it, choose "More info", then "Run anyway".

**GNOME**: the tray icon only shows with the [AppIndicator extension](https://extensions.gnome.org/extension/615/appindicator-support/), which Ubuntu ships enabled. Without it, launch Peridot again to bring the window back, or turn off "Close to tray" in the settings.

**Web**: the browser storage protects your keys less than the system keychain the desktop app uses. For an account you care about, use the desktop app, or log in with a browser extension or a remote signer so that the key never reaches Peridot.

**Android**: install Peridot from Zapstore to get its updates there too. The keys stay on the device, and Android neither backs them up nor moves them to a new phone. Back up Peridot from its settings, then restore the file on the new phone.

## Connect an app

1. Add an account to Peridot.
2. Choose "Add an app", then copy the `bunker://` link and paste it in the app. If the app shows a `nostrconnect://` link instead, open it: Peridot shows which app it is, and connects it once you accept. You can also paste the link in Peridot, or scan its QR code on Android.
3. Name the app, review what it may do, and finish.

The portable `.zip` of Windows, the `.tar.gz` of Linux and the web app do not open `nostrconnect://` links: paste them. The `.AppImage` opens them once a tool such as AppImageLauncher adds it to the system.

Peridot answers these apps only while it is running. On Android, it keeps running when you close it, with a permanent notification, unless you turn off "Run in the background" in the settings. On the web, keep its tab open.

The apps of an Android device need no link: pick Peridot when one of them offers to log in with a signer app. Peridot answers them even when it is closed.

## Build from source

With the stable channel of Flutter:

```sh
flutter pub get
flutter run -d macos    # or linux, windows, chrome, or the id of an Android device
```

On Linux, the build also needs `clang cmake ninja-build pkg-config libgtk-3-dev libx11-dev libxi-dev libstdc++-12-dev libsecret-1-dev`.

To run the tests:

```sh
flutter test
flutter test --platform chrome test/storage/indexed_db_app_storage_test.dart
```

## License

[MIT](LICENSE)
