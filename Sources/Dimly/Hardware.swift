import AppKit
import IOKit

protocol DisplayDevice: AnyObject {
  var builtIn: Bool { get }
  var id: UInt32 { get }
  // False when no DDC route was matched to the display.
  var routed: Bool { get }
  func discoverControls() -> Capabilities?
  func normalized(_ value: Int, for control: Control) -> Int
  func read(_ control: Control) -> Int?
  func write(_ percent: Int, to control: Control) -> Bool
}

extension DisplayDevice {
  var routed: Bool { true }
  func discoverControls() -> Capabilities? { nil }
  func normalized(_ value: Int, for control: Control) -> Int { value }
}

final class Hardware: DisplayDevice {
  private typealias Transfer =
    @convention(c) (UnsafeRawPointer, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> Int32
  private typealias Get = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
  private typealias SetValue = @convention(c) (UInt32, Float) -> Int32
  private let io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
  private let ds = dlopen(
    "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
  let id: UInt32
  let builtIn: Bool
  private let bus: AVBus?
  private var av: UnsafeRawPointer? { bus?.handle }
  var routed: Bool { builtIn || bus != nil }
  private var capabilities: Capabilities?
  private var maxima = [Control: Int]()
  private var requested = false
  init(_ id: UInt32, bus: AVBus?) {
    self.id = id
    builtIn = CGDisplayIsBuiltin(id) != 0
    self.bus = bus
  }
  func discoverControls() -> Capabilities? {
    guard !requested, let av, let io, let f = dlsym(io, "IOAVServiceReadI2C") else {
      return capabilities
    }
    requested = true
    let started = ProcessInfo.processInfo.systemUptime
    capabilities = Capabilities.load { offset in
      guard ProcessInfo.processInfo.systemUptime - started < 2.5 else { return nil }
      guard self.send([0x83, 0xf3, UInt8(offset >> 8), UInt8(offset & 255)]) else { return nil }
      usleep(80000)
      var r = [UInt8](repeating: 0, count: 38)
      guard unsafeBitCast(f, to: Transfer.self)(av, 0x37, 0, &r, 38) == 0 else { return nil }
      return r
    }
    return capabilities
  }
  deinit {
    if let io { dlclose(io) }
    if let ds { dlclose(ds) }
  }
  private func send(_ payload: [UInt8]) -> Bool {
    guard let av, let io, let f = dlsym(io, "IOAVServiceWriteI2C") else { return false }
    var data = payload + [payload.reduce(UInt8(0x3f), ^)]
    let count = UInt32(data.count)
    return unsafeBitCast(f, to: Transfer.self)(av, 0x37, 0x51, &data, count) == 0
  }
  // Called exclusively on the panel's serial I/O queue.
  func read(_ control: Control = .brightness) -> Int? {
    if builtIn {
      guard control == .brightness, let ds, let f = dlsym(ds, "DisplayServicesGetBrightness") else {
        return nil
      }
      var v: Float = 0
      guard unsafeBitCast(f, to: Get.self)(id, &v) == 0, (0...1).contains(v) else { return nil }
      return Int((v * 100).rounded())
    }
    guard let av, let io, let f = dlsym(io, "IOAVServiceReadI2C") else { return nil }
    for _ in 0..<3 {
      guard send([0x82, 1, control.rawValue]) else {
        usleep(50000)
        continue
      }
      usleep(80000)
      var reply = [UInt8](repeating: 0, count: 11)
      if unsafeBitCast(f, to: Transfer.self)(av, 0x37, 0, &reply, 11) == 0,
        let result = control.reading(reply)
      {
        maxima[control] = result.maximum
        return result.value
      }
      usleep(60000)
    }
    return nil
  }
  func normalized(_ value: Int, for control: Control) -> Int {
    guard !control.choices, let max = maxima[control], max > 0 else { return value }
    return (((max * value + 50) / 100) * 100 + max / 2) / max
  }
  func write(_ percent: Int, to control: Control = .brightness) -> Bool {
    guard control.canWrite(percent), CGDisplayIsOnline(id) != 0 else { return false }
    if builtIn {
      guard control == .brightness, let ds, let f = dlsym(ds, "DisplayServicesSetBrightness") else {
        return false
      }
      return unsafeBitCast(f, to: SetValue.self)(id, Float(percent) / 100) == 0
    }
    guard let maximum = maxima[control],
      let code = control.encode(
        percent, maximum: maximum, allowed: capabilities?.options[control] ?? [])
    else { return false }
    let ok = send([0x84, 3, control.rawValue, UInt8(code >> 8), UInt8(code & 255)])
    usleep(60000)
    return ok
  }
}
