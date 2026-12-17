import XCTest

@testable import Dimly

final class PreferenceTests: XCTestCase {
  // A monitor that another computer can change, that may not answer DDC yet and that may
  // ignore writes for a while.
  final class Monitor: DisplayDevice {
    let id: UInt32
    let builtIn = false
    let routed: Bool
    private let lock = NSLock()
    private var level: Int?
    private var silentReads: Int
    private var ignored: Int
    private var rejected: Set<Int>
    private var log = [Int]()
    init(_ id: UInt32 = 7, level: Int?, silentReads: Int = 0, ignored: Int = 0,
         rejected: Set<Int> = [], routed: Bool = true) {
      self.id = id
      self.level = level
      self.silentReads = silentReads
      self.ignored = ignored
      self.rejected = rejected
      self.routed = routed
    }
    var brightness: Int? {
      get { lock.withLock { level } }
      set { lock.withLock { level = newValue } }
    }
    var writes: [Int] { lock.withLock { log } }
    func read(_ control: Control) -> Int? {
      lock.withLock {
        guard control == .brightness, routed else { return nil }
        if silentReads > 0 {
          silentReads -= 1
          return nil
        }
        return level
      }
    }
    func write(_ percent: Int, to control: Control) -> Bool {
      lock.withLock {
        guard control == .brightness, routed else { return false }
        log.append(percent)
        if ignored > 0 {
          ignored -= 1
        } else if !rejected.contains(percent) {
          level = percent
        }
        return true
      }
    }
  }

  private let fast = PanelTiming(
    settle: 0.02, restore: [0.02, 0.03, 0.04], probe: [0.02, 0.03, 0.05], recover: [0.1, 0.2])
  private var store: UserDefaults!
  private var suite = ""
  override func setUp() {
    suite = "test-" + UUID().uuidString
    store = UserDefaults(suiteName: suite)!
  }
  override func tearDown() { store.removePersistentDomain(forName: suite) }

  private func panel(_ hw: Monitor, _ id: String = "dell") -> Panel {
    Panel(hw: hw, id: id, name: "Dell", defaults: store, timing: fast)
  }
  private func wait(_ seconds: Double = 2, _ ready: () -> Bool) {
    let deadline = Date().addingTimeInterval(seconds)
    while !ready() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    XCTAssertTrue(ready())
  }
  private func idle(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
  // Leave a manual choice from an earlier session on this display.
  private func choose(_ value: Int, id: String = "dell") {
    let hw = Monitor(level: 80)
    let p = panel(hw, id)
    wait { !p.loading }
    p.set(.brightness, value)
    p.finish()
  }

  func testFirstUseKeepsMonitorValue() {
    let hw = Monitor(level: 95)
    let p = panel(hw)
    wait { !p.loading }
    idle(0.2)
    XCTAssertNil(p.preferred)
    XCTAssertEqual(p.current, 95)
    XCTAssertTrue(hw.writes.isEmpty)
    p.finish()
  }

  func testReconnectReappliesManualChoicePerDisplay() {
    choose(42)
    XCTAssertEqual(store.object(forKey: Panel.preferenceKey("dell")) as? Int, 42)
    // Another computer changed the same monitor while it was away.
    let dell = Monitor(level: 95)
    let other = Monitor(8, level: 70)
    let p = panel(dell)
    let q = panel(other, "other")
    wait { p.current == 42 && p.pendingPreference == nil }
    XCTAssertEqual(dell.brightness, 42)
    XCTAssertEqual(p.preferred, 42)
    wait { !q.loading }
    XCTAssertNil(q.preferred)
    XCTAssertTrue(other.writes.isEmpty)
    // The restored choice is the automation baseline.
    p.profile.enabled = true
    p.profile.fade = 1
    p.tick(idle: 1800, paused: false, hour: 11, app: nil)
    idle(1.05)
    p.tick(idle: 1802, paused: false, hour: 11, app: nil)
    XCTAssertEqual(p.current, 20)
    p.tick(idle: 0, paused: false, hour: 11, app: nil)
    XCTAssertEqual(p.current, 42)
    p.finish()
    q.finish()
  }

  func testOnlyManualPathsChangePreference() {
    let hw = Monitor(level: 80)
    let p = panel(hw)
    wait { !p.loading }
    p.set(.brightness, 42)
    XCTAssertEqual(p.preferred, 42)
    // Idle fade, night cap and the automatic restore leave the choice alone.
    p.profile.enabled = true
    p.profile.fade = 1
    p.automation.evening = true
    p.tick(idle: 1800, paused: false, hour: 23, app: nil)
    idle(1.05)
    p.tick(idle: 1802, paused: false, hour: 23, app: nil)
    XCTAssertEqual(p.current, 20)
    p.restore()
    XCTAssertEqual(p.preferred, 42)
    p.automation.evening = false
    p.tick(idle: 0, paused: false, hour: 12, app: nil)
    XCTAssertEqual(p.current, 42)
    // An outside change seen by a refresh read is shown, not saved.
    idle(0.1)
    hw.brightness = 95
    p.refresh()
    wait { p.current == 95 }
    XCTAssertEqual(p.preferred, 42)
    // Explicit same-value selection, presets and shortcut steps are manual.
    p.set(.brightness, 95)
    XCTAssertEqual(p.preferred, 95)
    p.apply(Preset(name: "Work", brightness: 60))
    XCTAssertEqual(p.preferred, 60)
    p.adjust(.brightness, -5)
    XCTAssertEqual(p.preferred, 55)
    p.finish()
    let next = panel(Monitor(level: 55))
    XCTAssertEqual(next.preferred, 55)
    next.finish()
  }

  func testDelayedDDCIsProbedAndRestored() {
    choose(42)
    // No reply at connection, then writes that only stick on a later attempt.
    let hw = Monitor(level: 95, silentReads: 2, ignored: 2)
    let p = panel(hw)
    wait { !p.loading }
    XCTAssertTrue(p.software)
    // Manual software dimming during the fallback is temporary.
    p.set(.brightness, 30)
    XCTAssertEqual(p.preferred, 42)
    wait { !p.software && p.current == 42 && p.pendingPreference == nil }
    XCTAssertEqual(hw.brightness, 42)
    XCTAssertEqual(hw.writes, [42, 42, 42])
    XCTAssertNil(p.error)
    p.finish()
  }

  func testMonitorWithoutDDCStaysOnSoftwareFallback() {
    choose(42)
    let hw = Monitor(level: nil)
    let p = panel(hw)
    wait { !p.loading }
    idle(0.3)
    XCTAssertTrue(p.software)
    XCTAssertTrue(hw.writes.isEmpty)
    p.set(.brightness, 40)
    XCTAssertEqual(p.current, 40)
    XCTAssertEqual(p.preferred, 42)
    p.finish()
  }

  func testManualChangeSupersedesDelayedRestore() {
    choose(42)
    let hw = Monitor(level: 95, rejected: [42])
    let p = panel(hw)
    wait { p.pendingPreference == 42 && !hw.writes.isEmpty }
    p.set(.brightness, 60)
    XCTAssertNil(p.pendingPreference)
    idle(0.5)
    XCTAssertEqual(hw.writes.last, 60)
    XCTAssertEqual(hw.writes.filter { $0 == 42 }.count, 1)
    XCTAssertEqual(p.current, 60)
    XCTAssertEqual(p.preferred, 60)
    p.finish()
  }

  func testSameValueWinsOverRestoreInFlight() {
    choose(42)
    var slow = fast
    slow.settle = 0.3
    let hw = Monitor(level: 95)
    let p = Panel(hw: hw, id: "dell", name: "Dell", defaults: store, timing: slow)
    // The restore write has landed but its readback has not, so 95% is still shown.
    wait { hw.writes == [42] }
    XCTAssertEqual(p.current, 95)
    XCTAssertEqual(p.pendingPreference, 42)
    p.set(.brightness, 95)
    XCTAssertNil(p.pendingPreference)
    wait { hw.brightness == 95 }
    idle(0.5)
    XCTAssertEqual(hw.writes, [42, 95])
    XCTAssertEqual(p.current, 95)
    XCTAssertEqual(p.preferred, 95)
    XCTAssertNil(p.error)
    p.finish()
    XCTAssertEqual(hw.brightness, 95)
  }

  func testSoftwareDimmingIsNotRestoredToHardware() {
    var slow = fast
    slow.probe = [0.3]
    let hw = Monitor(level: 80, silentReads: 1)
    let p = Panel(hw: hw, id: "dell", name: "Dell", defaults: store, timing: slow)
    wait { !p.loading }
    XCTAssertTrue(p.software)
    // Idle dimming starts on the software fallback with a 100% baseline.
    p.profile.enabled = true
    p.profile.fade = 1
    p.tick(idle: 1800, paused: false, hour: 11, app: nil)
    idle(0.1)
    p.tick(idle: 1800.1, paused: false, hour: 11, app: nil)
    XCTAssertLessThan(p.current ?? 100, 100)
    // Hardware becomes ready. Activity and quitting must not push 100% to the monitor.
    wait { !p.software && p.current == 80 }
    p.tick(idle: 0, paused: false, hour: 11, app: nil)
    idle(0.2)
    p.finish()
    XCTAssertTrue(hw.writes.isEmpty)
    XCTAssertEqual(hw.brightness, 80)
    XCTAssertNil(p.preferred)
  }

  func testRestoreGivesUpInsteadOfFighting() {
    choose(42)
    let hw = Monitor(level: 95, rejected: [42])
    let p = panel(hw)
    wait { !p.loading && p.pendingPreference == nil && p.error != nil }
    XCTAssertEqual(hw.writes, Array(repeating: 42, count: fast.restore.count + 1))
    XCTAssertEqual(p.current, 95)
    XCTAssertEqual(p.preferred, 42)
    // Later outside changes during the same connection are not fought.
    hw.brightness = 70
    p.refresh()
    wait { p.current == 70 }
    idle(0.3)
    XCTAssertEqual(hw.writes.count, fast.restore.count + 1)
    p.finish()
  }

  func testDisconnectCancelsPendingRestore() {
    choose(42)
    let hw = Monitor(level: 95, rejected: [42])
    let p = panel(hw)
    wait { !hw.writes.isEmpty }
    p.finish()
    let count = hw.writes.count
    idle(0.4)
    XCTAssertEqual(hw.writes.count, count)
    XCTAssertEqual(store.object(forKey: Panel.preferenceKey("dell")) as? Int, 42)
  }

  func testMissingRouteIsRediscovered() {
    choose(42)
    let missing = Monitor(level: nil, routed: false)
    let ready = Monitor(level: 95)
    var calls = 0
    let controller = Controller()
    controller.defaults = store
    controller.timing = fast
    controller.discover = {
      calls += 1
      return [.init(hw: calls == 1 ? missing : ready, key: "dell", name: "Dell")]
    }
    controller.reload()
    let first = controller.panels[0]
    wait { !first.loading }
    XCTAssertTrue(first.software)
    wait(3) { controller.panels[0] !== first && controller.panels[0].current == 42 }
    XCTAssertEqual(ready.brightness, 42)
    XCTAssertEqual(controller.panels[0].name, "Dell")
    XCTAssertFalse(controller.panels[0].software)
    let total = calls
    idle(0.4)
    XCTAssertEqual(calls, total)
    controller.panels.forEach { $0.finish() }
  }
}
