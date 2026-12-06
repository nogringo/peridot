import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var focusReturn: FocusReturn?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    focusReturn = FocusReturn(messenger: flutterViewController.engine.binaryMessenger)

    // The view only launches the engine when it first appears, which a login
    // launch hidden in the menu bar never does.
    flutterViewController.engine.run(withEntrypoint: nil)

    super.awakeFromNib()
  }
}

/// The app in front when Peridot brought its window forward without the
/// focus, to give the keyboard back to once the user answered.
private final class FocusReturn {
  private let channel: FlutterMethodChannel
  private var previous: NSRunningApplication?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "peridot/focus", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "remember":
        self?.remember()
        result(nil)
      case "restore":
        result(self?.restore() ?? false)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func remember() {
    // Peridot in front: the user clicked it after an earlier request, keep the app from before.
    guard let front = NSWorkspace.shared.frontmostApplication,
      front.processIdentifier != NSRunningApplication.current.processIdentifier
    else { return }
    previous = front
  }

  private func restore() -> Bool {
    guard let app = previous, !app.isTerminated else { return false }
    previous = nil
    // Activation is cooperative since macOS 14: the active app yields first.
    if #available(macOS 14.0, *) {
      NSApp.yieldActivation(to: app)
    }
    return app.activate(options: [])
  }
}
