import Combine
import SwiftUI

final class Delegate: NSObject, NSApplicationDelegate {
  let model = Controller()
  let pop = NSPopover()
  var item: NSStatusItem!
  var reminder: AnyCancellable?
  func applicationDidFinishLaunching(_ notification: Notification) {
    let apps = NSRunningApplication.runningApplications(
      withBundleIdentifier: "local.solovyev.Dimly")
    if apps.count > 1 {
      NSApp.terminate(nil)
      return
    }
    model.start()
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(
      systemSymbolName: "sun.horizon.fill", accessibilityDescription: "Dimly")
    item.button?.target = self
    item.button?.action = #selector(toggle)
    item.button?.toolTip = "Dimly"
    reminder = model.$reminder.sink { [weak self] due in
      let icon = due ? "moon.zzz.fill" : "sun.horizon.fill"
      self?.item.button?.image = NSImage(systemSymbolName: icon, accessibilityDescription: "Dimly")
      self?.item.button?.toolTip =
        due ? "Dimly · Four hours awake. Consider display sleep." : "Dimly"
    }
    pop.behavior = .transient
    let host = NSHostingController(rootView: Content(model: model))
    host.sizingOptions = [.preferredContentSize]
    pop.contentViewController = host
    if CommandLine.arguments.contains("--show") { toggle() }
  }
  @objc func toggle() {
    if pop.isShown {
      pop.performClose(nil)
    } else if let button = item.button {
      model.panels.forEach { $0.refresh() }
      NSApp.activate(ignoringOtherApps: true)
      pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }
  }
  func applicationWillTerminate(_ notification: Notification) {
    model.panels.forEach { $0.finish() }
  }
}

@main struct Dimly {
  static func main() {
    let app = NSApplication.shared
    if CommandLine.arguments.contains("--probe") {
      let screens = NSScreen.screens
      let ids = screens.compactMap {
        ($0.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value
      }
      let single = ids.filter { CGDisplayIsBuiltin($0) == 0 }.count == 1
      for id in ids {
        let hw = Hardware(id, single: single)
        let v = hw.read()
        print(id, v as Any)
        if !hw.builtIn, let v, v >= 10 {
          let ok = hw.write(v - 1)
          usleep(350000)
          let actual = hw.read()
          for _ in 0..<3 {
            _ = hw.write(v)
            usleep(350000)
            if hw.read() == v { break }
          }
          print("write", ok, "observed", actual as Any, "restored", hw.read() as Any)
        }
      }
      return
    }
    let delegate = Delegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
  }
}
