import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // The view only launches the engine when it first appears, which a login
    // launch hidden in the menu bar never does.
    flutterViewController.engine.run(withEntrypoint: nil)

    super.awakeFromNib()
  }
}
