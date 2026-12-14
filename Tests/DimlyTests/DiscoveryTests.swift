import XCTest

@testable import Dimly

final class DiscoveryTests: XCTestCase {
  func testReversedBusesAndDuplicates() {
    let identity = DisplayIdentity(123, 456, 0)
    let a = DisplayRoute(port: "dispext0", identity: identity)
    let b = DisplayRoute(port: "dispext1", identity: identity)
    let c = DisplayRoute(port: nil, identity: identity)
    XCTAssertEqual(DisplayRoute.match(screens: [a, b], buses: [b, a]), [0: 1, 1: 0])
    XCTAssertTrue(DisplayRoute.match(screens: [a, b], buses: [c, c]).isEmpty)
    XCTAssertTrue(DisplayRoute.match(screens: [a, b], buses: [c]).isEmpty)
    XCTAssertTrue(DisplayRoute.match(screens: [a], buses: [b]).isEmpty)
    XCTAssertEqual(
      DisplayRoute.port(in: "IOService:/AppleARMPE/dispext2@8000/AppleCLCD2"), "dispext2")
    XCTAssertEqual(
      DisplayRoute.port(
        in: "IOService:/dcp@23/AFK/dispext2:dcpav-service-epic:0/DCPAVServiceProxy"), "dispext2")
  }
  func testEDID() {
    var bytes = [UInt8](repeating: 0, count: 128)
    bytes.replaceSubrange(
      0..<16,
      with: [0, 255, 255, 255, 255, 255, 255, 0, 0x10, 0xac, 0xb5, 0xd1, 0x53, 0x47, 0x37, 0x30])
    bytes[127] = 0 &- bytes.reduce(UInt8(0), &+)
    let identity = DisplayIdentity(edid: Data(bytes))
    XCTAssertEqual(identity, DisplayIdentity(4268, 53685, 808_929_107))
    let a = DisplayRoute(port: nil, identity: identity)
    let b = DisplayRoute(port: nil, identity: DisplayIdentity(4268, 53685, 9))
    let c = DisplayRoute(port: nil, identity: DisplayIdentity(5, 12, 0))
    XCTAssertEqual(DisplayRoute.match(screens: [a, b, c], buses: [b, c, a]), [0: 2, 1: 0, 2: 1])
    bytes[8] = 0
    XCTAssertNil(DisplayIdentity(edid: Data(bytes)))
  }
  func testScaledRangeAndChoiceValidation() {
    func packet(_ current: Int, _ maximum: Int) -> [UInt8] {
      let p: [UInt8] = [
        110, 136, 2, 0, 16, 0, UInt8(maximum >> 8), UInt8(maximum & 255), UInt8(current >> 8),
        UInt8(current & 255),
      ]
      return p + [p.reduce(UInt8(0x50), ^)]
    }
    XCTAssertEqual(Control.brightness.decode(packet(128, 255)), 50)
    XCTAssertEqual(Control.brightness.decode(packet(512, 1024)), 50)
    XCTAssertNil(Control.brightness.decode(packet(0, 0)))
    XCTAssertEqual(Control.contrast.encode(50, maximum: 1024, allowed: []), 512)
    XCTAssertNil(Control.input.encode(27, maximum: 255, allowed: [15, 17]))
    XCTAssertEqual(Control.input.encode(15, maximum: 255, allowed: [15, 17]), 15)
  }
  func testChunkedCapabilities() {
    let bytes = Array(
      "(prot(monitor)type(LCD)model(Brand X) vcp(10 12 14(01 02 0a) 60(0f 11 12) 62(FF FE) EA(F800 F801))mccs_ver(2.2))"
        .utf8)
    func response(_ offset: Int) -> [UInt8] {
      let part = bytes.dropFirst(offset).prefix(11)
      let data: [UInt8] = [110, UInt8(131 + part.count), 227, 0, UInt8(offset)] + part
      return data + [data.reduce(UInt8(0x50), ^)]
    }
    let caps = Capabilities.load(fetch: response)
    XCTAssertEqual(caps?.options[.input], [15, 17, 18])
    XCTAssertEqual(caps?.options[.color], [1, 2, 10])
    XCTAssertEqual(caps?.supported, [.brightness, .volume, .color, .contrast, .input])
    XCTAssertNil(Capabilities.load { _ in response(0) })
    XCTAssertNil(Capabilities("(vcp(10 14(01 0b)"))
    XCTAssertNil(Capabilities.load { _ in [110, 132, 227, 0, 0, 5, 5] })
  }
  final class Mock: DisplayDevice {
    let id: UInt32
    let builtIn = false
    let features: String
    var state: [Control: Int]
    init(_ id: UInt32, _ features: String, _ state: [Control: Int]) {
      self.id = id
      self.features = features
      self.state = state
    }
    func read(_ control: Control) -> Int? { state[control] }
    func discoverControls() -> Capabilities? { Capabilities(features) }
    func write(_ n: Int, to control: Control) -> Bool {
      state[control] = n
      return true
    }
  }
  func testIndependentMonitorsAndSoftwareFallback() {
    let suite = "test-" + UUID().uuidString
    let store = UserDefaults(suiteName: suite)!
    defer { store.removePersistentDomain(forName: suite) }
    let a = Mock(10000, "(vcp(10 62 60(0f 11)))", [.brightness: 80, .volume: 10, .input: 15])
    let b = Mock(10001, "(vcp(10 12))", [.brightness: 30, .volume: 90, .contrast: 40])
    let c = Mock(10002, "(vcp(62))", [.volume: 25])
    let displays = [a, b, c].map {
      Panel(hw: $0, id: String($0.id), name: "Monitor", defaults: store)
    }
    let deadline = Date().addingTimeInterval(2)
    while displays.contains(where: { $0.loading }) && Date() < deadline {
      RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    XCTAssertFalse(displays.contains { $0.loading })
    XCTAssertNil(displays[1].values[.volume])
    XCTAssertTrue(displays[2].software)
    XCTAssertFalse(displays[2].hasPicture)
    XCTAssertEqual(displays[0].choices[.input], [15, 17])
    displays[0].set(.input, 27)
    displays[0].set(.volume, 55)
    displays[1].set(.brightness, 70)
    displays[2].set(.brightness, 40)
    XCTAssertEqual(displays[2].current, 40)
    displays.forEach { $0.finish() }
    XCTAssertEqual(a.state, [.brightness: 80, .volume: 55, .input: 15])
    XCTAssertEqual(b.state, [.brightness: 70, .volume: 90, .contrast: 40])
    XCTAssertEqual(c.state, [.volume: 25])
  }
}
