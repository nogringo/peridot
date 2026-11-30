# Peridot

Nostr bunker for desktop. Protect your Nostr identity, verify requests before the apps get it.

## Usage

Download the latest version from [releases](https://github.com/nogringo/peridot/releases) or use the [web app](https://nogringo.github.io/peridot/).

### macOS

**Note:** The app is not code-signed. To open it:
1. Right-click the app and select "Open" (instead of double-clicking)
2. Click "Open" in the warning dialog

Or after trying to open:
1. Go to System Settings > Privacy & Security
2. Find "Peridot was blocked" and click "Open Anyway"

### Linux

Closing the window keeps Peridot running in the system tray, so it can keep answering requests. When it starts at login, it starts there too, without a window. On GNOME the tray icon only shows with the [AppIndicator extension](https://extensions.gnome.org/extension/615/appindicator-support/) (Ubuntu ships it enabled). Without it, launch Peridot again to bring the window back, or turn off "Close to tray" in the settings.

## Screenshots

![Settings](assets/images/settings.png)
![Application](assets/images/application.png)
![Request](assets/images/request.png)
