import XCTest

@testable import Dimly

final class UpdateTests: XCTestCase {
  private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
  private func text(_ name: String) throws -> String {
    try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)
  }
  private func info() throws -> [String: Any] {
    let data = try Data(contentsOf: root.appendingPathComponent("Info.plist"))
    return try XCTUnwrap(
      PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
  }

  func testShippedUpdatePolicy() throws {
    let plist = try info()
    XCTAssertEqual(plist["CFBundleIdentifier"] as? String, "local.solovyev.Dimly")
    XCTAssertEqual(plist["CFBundleShortVersionString"] as? String, "0.4.0")
    XCTAssertEqual(plist["CFBundleVersion"] as? String, "4")
    XCTAssertEqual(
      plist["SUFeedURL"] as? String,
      "https://github.com/setixela/Dimly/releases/latest/download/appcast.xml")
    XCTAssertEqual(plist["SUPublicEDKey"] as? String, "9eXATIvFVkx1NSKpkXoVWV8nJ3AFb1QtHKF5u6LjXI8=")
    let key = try XCTUnwrap(Data(base64Encoded: plist["SUPublicEDKey"] as? String ?? ""))
    XCTAssertEqual(key.count, 32)
    for flag in [
      "SURequireSignedFeed", "SURequireFeedBundleIdentifier", "SUVerifyUpdateBeforeExtraction",
      "SUEnableAutomaticChecks", "SUAutomaticallyUpdate",
    ] {
      XCTAssertEqual(plist[flag] as? Bool, true, flag)
    }
    XCTAssertEqual(plist["SUAllowsKeyRotationBeforeExtraction"] as? Bool, false)
    XCTAssertEqual(plist["SUSignedFeedFailureExpirationInterval"] as? Int, 0)
    XCTAssertFalse(try text("Info.plist").contains("http://"))
  }

  func testPinnedSparkleAndEmbedding() throws {
    let package = try text("Package.swift")
    XCTAssertTrue(
      package.contains(
        "https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-for-Swift-Package-Manager.zip"
      ))
    XCTAssertTrue(
      package.contains("f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15"))
    XCTAssertTrue(package.contains("@executable_path/../Frameworks"))
    let build = try text("build.sh")
    XCTAssertTrue(build.contains("ditto .build/release/Sparkle.framework"))
    XCTAssertTrue(build.contains("codesign --verify --strict"))
    XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("appcast.xml").path))
  }

  func testUpdaterRunsOnlyFromConfiguredAppBundle() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    func bundle(_ name: String, _ keys: [String: Any]) throws -> Bundle {
      let contents = dir.appendingPathComponent(name).appendingPathComponent("Contents")
      try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
      var plist: [String: Any] = ["CFBundleIdentifier": "test.\(UUID().uuidString)"]
      plist.merge(keys) { $1 }
      try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        .write(to: contents.appendingPathComponent("Info.plist"))
      return try XCTUnwrap(Bundle(url: dir.appendingPathComponent(name)))
    }
    let shipped = try info().filter { $0.key.hasPrefix("SU") }
    XCTAssertTrue(Updates.eligible(try bundle("Dimly.app", shipped)))
    XCTAssertFalse(Updates.eligible(try bundle("Plain.app", [:])))
    XCTAssertFalse(Updates.eligible(try bundle("NoKey.app", ["SUFeedURL": "https://example.invalid"])))
    XCTAssertFalse(Updates.eligible(try bundle("Dimly.bundle", shipped)))
    // Tests run from an .xctest bundle and must never start Sparkle.
    XCTAssertFalse(Updates.eligible(.main))
    let updates = Updates()
    updates.start()
    XCTAssertFalse(updates.available)
    updates.check()
    updates.setAutomatic(false)
    XCTAssertFalse(updates.automatic)
  }
}
