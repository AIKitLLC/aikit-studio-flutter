import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    // Compact Antigravity-style desktop window geometry.
    let compactSize = NSSize(width: 860, height: 640)
    self.minSize = NSSize(width: 460, height: 520)
    self.setContentSize(compactSize)
    self.center()
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
