import XCTest

@testable import Dimly

final class DeviceTests: XCTestCase {
  func testRealReplies() {
    XCTAssertEqual(Control.brightness.decode([110, 136, 2, 0, 16, 0, 0, 100, 0, 100, 164]), 100)
    func packet(_ data: [UInt8]) -> [UInt8] {
      let head: [UInt8] = [110, 136, 2, 0] + data
      return head + [head.reduce(UInt8(0x50), ^)]
    }
    let volume = packet([98, 0, 0, 100, 0, 50])
    XCTAssertEqual(Control.volume.decode(volume), 50)
    XCTAssertNil(Control.sharpness.decode(volume))
    XCTAssertNil(Control.volume.decode(Array(volume.dropLast())))
    XCTAssertNil(Control.volume.decode(Array(volume.dropLast()) + [0]))
    XCTAssertNil(Control.volume.decode(packet([98, 0, 0, 100, 0, 101])))
    XCTAssertEqual(Control.hours.decode(packet([192, 0, 255, 255, 1, 16])), 272)
    XCTAssertEqual(Control.input.decode(packet([96, 0, 27, 27, 27, 27])), 27)
    XCTAssertFalse(Control.hours.canWrite(1))
    XCTAssertNil(Control.input.encode(12, maximum: 27, allowed: [17, 27]))
  }
  func testNightAndAppRules() {
    var settings = Automation()
    settings.evening = true
    settings.rules = [
      AppRule(id: "voice", name: "Voice"), AppRule(id: "player", name: "Player", limit: 50),
    ]
    var p = Profile()
    p.enabled = true
    func level(_ hour: Int, _ id: String?, _ paused: Bool = false) -> Int {
      settings.target(profile: p, baseline: 90, idle: 2000, paused: paused, hour: hour, app: id)
    }
    XCTAssertEqual(level(7, "voice"), 90)
    XCTAssertEqual(level(21, "player"), 50)
    XCTAssertEqual(level(22, "voice"), 35)
    XCTAssertEqual(level(1, "player"), 35)
    XCTAssertEqual(level(6, "work"), 20)
    XCTAssertEqual(level(6, "work", true), 90)
    settings.start = 9
    settings.end = 13
    XCTAssertEqual(level(12, "voice"), 35)
    XCTAssertEqual(level(13, "voice"), 90)
    p.enabled = false
    XCTAssertEqual(level(9, nil), 35)
  }

  private final class Mock: DisplayDevice {
    let id: UInt32 = 2
    let builtIn = false
    var values: [Control: Int] = [.brightness: 85, .volume: 50, .contrast: 75, .sharpness: 50]
    func read(_ control: Control) -> Int? { values[control] }
    func write(_ percent: Int, to control: Control) -> Bool {
      values[control] = percent
      return true
    }
  }
  private func waitFor(_ ready: () -> Bool) {
    let deadline = Date().addingTimeInterval(2)
    while !ready() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    XCTAssertTrue(ready())
  }
  func testPanelLifecycle() {
    let suite = "test-" + UUID().uuidString
    let store = UserDefaults(suiteName: suite)!
    defer { store.removePersistentDomain(forName: suite) }
    let hw = Mock()
    let panel = Panel(hw: hw, id: "desk", name: "Dell", defaults: store)
    waitFor { !panel.loading }
    panel.mute()
    XCTAssertEqual(panel.values[.volume], 0)
    panel.mute()
    XCTAssertEqual(panel.values[.volume], 50)
    panel.save("Desk")
    panel.apply(Preset(name: "Low", brightness: 55, contrast: 65))
    XCTAssertEqual(panel.current, 55)
    panel.apply(panel.automation.saved[0])
    XCTAssertEqual(panel.values[.contrast], 75)
    XCTAssertEqual(panel.current, 85)
    panel.profile.enabled = true
    panel.profile.fade = 1
    panel.tick(idle: 1800, paused: false, hour: 11, app: nil)
    RunLoop.main.run(until: Date().addingTimeInterval(1.05))
    panel.tick(idle: 1802, paused: false, hour: 11, app: nil)
    XCTAssertEqual(panel.current, 20)
    panel.tick(idle: 0, paused: false, hour: 11, app: nil)
    XCTAssertEqual(panel.current, 85)
    panel.finish()
    XCTAssertEqual(hw.values[.brightness], 85)
    XCTAssertEqual(hw.values[.volume], 50)
    let next = Panel(hw: hw, id: "desk", name: "Dell", defaults: store)
    let other = Panel(hw: Mock(), id: "other", name: "Second", defaults: store)
    XCTAssertEqual(next.automation.saved.first?.name, "Desk")
    XCTAssertTrue(next.profile.enabled)
    XCTAssertFalse(other.profile.enabled)
    XCTAssertEqual(other.automation.saved.first?.name, "Work")
    next.finish()
    other.finish()
  }
}
