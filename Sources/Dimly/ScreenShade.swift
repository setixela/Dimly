import AppKit

// The overlay is owned and removed on the main thread. No display gamma tables
// or persistent system settings are modified.
final class ScreenShade {
  private var window: NSWindow?
  func show(_ percent: Int, on display: UInt32) {
    if percent >= 100 {
      clear()
      return
    }
    guard
      let screen = NSScreen.screens.first(where: {
        ($0.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value == display
      })
    else {
      clear()
      return
    }
    if window == nil {
      let layer = NSWindow(
        contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
      layer.isReleasedWhenClosed = false
      layer.isOpaque = false
      layer.backgroundColor = .black
      layer.ignoresMouseEvents = true
      layer.hasShadow = false
      layer.level = .statusBar
      layer.collectionBehavior = [
        .canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle,
      ]
      layer.animationBehavior = .none
      window = layer
    }
    window?.setFrame(screen.frame, display: false)
    window?.alphaValue = 1 - Double(max(5, percent)) / 100
    window?.orderFrontRegardless()
  }
  func clear() {
    window?.orderOut(nil)
    window = nil
  }
}
