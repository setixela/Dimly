import Foundation
import Sparkle

// Signed Sparkle updates. Runs only from an app bundle that carries the feed and key,
// so `swift run`, tests and the --probe tool never contact the feed.
final class Updates: NSObject, ObservableObject {
  @Published private(set) var available = false
  @Published private(set) var automatic = false
  private var controller: SPUStandardUpdaterController?

  static func eligible(_ bundle: Bundle) -> Bool {
    func text(_ key: String) -> String? {
      (bundle.object(forInfoDictionaryKey: key) as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
    return bundle.bundleURL.pathExtension == "app" && text("SUFeedURL") != nil
      && text("SUPublicEDKey") != nil
  }

  // Start once after launch.
  func start(bundle: Bundle = .main) {
    guard controller == nil, Self.eligible(bundle) else { return }
    let updates = SPUStandardUpdaterController(
      startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    controller = updates
    available = true
    automatic =
      updates.updater.automaticallyChecksForUpdates
      && updates.updater.automaticallyDownloadsUpdates
  }

  func check() { controller?.checkForUpdates(nil) }

  // One switch covers checking, downloading and installing in the background.
  func setAutomatic(_ enabled: Bool) {
    guard let updater = controller?.updater else { return }
    updater.automaticallyChecksForUpdates = enabled
    updater.automaticallyDownloadsUpdates = enabled
    automatic = enabled
  }
}
