import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // A login launch stays hidden in the menu bar. The open-application event
  // that says so is only current inside this method.
  override func applicationDidFinishLaunching(_ notification: Notification) {
    let event = NSAppleEventManager.shared().currentAppleEvent
    let launchedAtLogin =
      event?.eventID == kAEOpenApplication
      && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    if !launchedAtLogin {
      mainFlutterWindow?.makeKeyAndOrderFront(nil)
    }
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !flag {
      mainFlutterWindow?.makeKeyAndOrderFront(self)
    }
    return true
  }

  override func application(_ application: NSApplication, open urls: [URL]) {
    guard let window = mainFlutterWindow as? MainFlutterWindow else { return }
    urls.forEach { window.links?.open($0.absoluteString) }
    window.makeKeyAndOrderFront(nil)
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
