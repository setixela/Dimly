import AppKit
import IOKit

protocol DisplayDevice: AnyObject {
  var builtIn: Bool { get }
  var id: UInt32 { get }
  func read(_ control: Control) -> Int?
  func write(_ percent: Int, to control: Control) -> Bool
}

final class Hardware: DisplayDevice {
  private typealias Create = @convention(c) (CFAllocator?, io_service_t) -> UnsafeRawPointer?
  private typealias Transfer =
    @convention(c) (UnsafeRawPointer, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> Int32
  private typealias Get = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
  private typealias SetValue = @convention(c) (UInt32, Float) -> Int32
  private let io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
  private let ds = dlopen(
    "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
  let id: UInt32
  let builtIn: Bool
  private var av: UnsafeRawPointer?
  init(_ id: UInt32, single: Bool) {
    self.id = id
    builtIn = CGDisplayIsBuiltin(id) != 0
    guard !builtIn, single, CGDisplayVendorNumber(id) == 4268, CGDisplayModelNumber(id) == 53685,
      let io, let fn = dlsym(io, "IOAVServiceCreateWithService")
    else { return }
    var it: io_iterator_t = 0
    guard IOServiceGetMatchingServices(0, IOServiceMatching("DCPAVServiceProxy"), &it) == 0 else {
      return
    }
    defer { IOObjectRelease(it) }
    var found = false
    while case let s = IOIteratorNext(it), s != 0 {
      defer { IOObjectRelease(s) }
      guard
        IORegistryEntryCreateCFProperty(s, "Location" as CFString, nil, 0)?.takeRetainedValue()
          as? String == "External"
      else { continue }
      if found {
        releaseAV()
        return
      }
      found = true
      av = unsafeBitCast(fn, to: Create.self)(nil, s)
    }
  }
  private func releaseAV() {
    if let av { Unmanaged<AnyObject>.fromOpaque(av).release() }
    av = nil
  }
  deinit {
    releaseAV()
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
        let value = control.decode(reply)
      {
        return value
      }
      usleep(60000)
    }
    return nil
  }
  func write(_ percent: Int, to control: Control = .brightness) -> Bool {
    guard control.canWrite(percent), CGDisplayIsOnline(id) != 0 else { return false }
    if builtIn {
      guard control == .brightness, let ds, let f = dlsym(ds, "DisplayServicesSetBrightness") else {
        return false
      }
      return unsafeBitCast(f, to: SetValue.self)(id, Float(percent) / 100) == 0
    }
    let ok = send([0x84, 3, control.rawValue, 0, UInt8(percent)])
    usleep(60000)
    return ok
  }
}

enum Control: UInt8, CaseIterable {
  case brightness = 0x10
  case volume = 0x62
  case contrast = 0x12
  case sharpness = 0x87
  case color = 0x14
  case red = 0x16
  case green = 0x18
  case blue = 0x1a
  case input = 0x60
  case hours = 0xc0

  var title: String { String(describing: self).capitalized }
  static let colors = [
    (5, "6500 K"), (8, "9300 K"), (1, "Native"), (11, "Preset B"), (12, "Preset C"),
  ]
  static let inputs = [(27, "USB-C"), (17, "HDMI")]
  func canWrite(_ value: Int) -> Bool {
    switch self {
    case .input: return Self.inputs.contains { $0.0 == value }
    case .color: return Self.colors.contains { $0.0 == value }
    case .hours: return false
    default: return (0...100).contains(value)
    }
  }
  func decode(_ r: [UInt8]) -> Int? {
    guard r.count == 11, r.prefix(4).elementsEqual([110, 136, 2, 0]),
      r[4] == rawValue, r.reduce(UInt8(0x50), ^) == 0
    else { return nil }
    let value = Int(r[8]) * 256 + Int(r[9])
    switch self {
    case .input, .color: return canWrite(Int(r[9])) ? Int(r[9]) : nil
    case .hours: return value < 65535 ? value : nil
    default: return r[6] == 0 && r[7] == 100 && canWrite(value) ? value : nil
    }
  }
}
