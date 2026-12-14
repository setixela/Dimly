import AppKit
import IOKit

struct DisplayIdentity: Equatable {
  let vendor, product, serial: UInt32
  init(_ vendor: UInt32, _ product: UInt32, _ serial: UInt32) {
    self.vendor = vendor
    self.product = product
    self.serial = serial
  }
  init?(edid: Data) {
    let b = Array(edid.prefix(128))
    guard b.count == 128, b.prefix(8).elementsEqual([0, 255, 255, 255, 255, 255, 255, 0]),
      b.reduce(UInt8(0), &+) == 0
    else { return nil }
    self.init(
      UInt32(b[8]) * 256 + UInt32(b[9]), UInt32(b[11]) * 256 + UInt32(b[10]),
      b[12...15].reversed().reduce(UInt32(0)) { ($0 << 8) | UInt32($1) })
  }
  var key: String { "panel-\(vendor)-\(product)-\(serial)" }
  func agrees(_ other: Self) -> Bool {
    vendor == other.vendor && product == other.product
      && (serial == 0 || other.serial == 0 || other.serial == serial)
  }
}

struct DisplayRoute {
  var port: String?
  var identity: DisplayIdentity?
  // The Mac's framebuffer and AV service are in different IORegistry subtrees.
  static func port(in path: String) -> String? {
    guard
      let range = path.range(of: #"/(dispext|disp)[0-9]+(?=[:@/])"#, options: .regularExpression)
    else { return nil }
    return String(path[range].dropFirst())
  }
  static func match(screens: [Self], buses: [Self]) -> [Int: Int] {
    // Never guess from enumeration order. Require a unique match in both directions.
    var candidates = [Int: Int]()
    for (i, screen) in screens.enumerated() {
      let compatible = buses.indices.filter { j in
        let bus = buses[j]
        if let a = screen.port, let b = bus.port, a != b { return false }
        if let a = screen.identity, let b = bus.identity, !a.agrees(b) { return false }
        return true
      }
      let byPort = compatible.filter { screen.port != nil && screen.port == buses[$0].port }
      let byID = compatible.filter { screen.identity != nil && buses[$0].identity != nil }
      if byPort.count == 1 {
        candidates[i] = byPort[0]
      } else if byID.count == 1 {
        candidates[i] = byID[0]
      } else if screens.count == 1 && buses.count == 1 && compatible.count == 1 {
        candidates[i] = 0
      }
    }
    return candidates.filter { _, j in candidates.values.filter { $0 == j }.count == 1 }
  }
}

final class AVBus {
  private typealias Create = @convention(c) (CFAllocator?, io_service_t) -> UnsafeRawPointer?
  private typealias CopyEDID =
    @convention(c) (UnsafeRawPointer, UnsafeMutablePointer<Unmanaged<CFData>?>) -> Int32
  let handle: UnsafeRawPointer
  let route: DisplayRoute
  private init?(service: io_service_t, library: UnsafeMutableRawPointer) {
    guard let fn = dlsym(library, "IOAVServiceCreateWithService"),
      let av = unsafeBitCast(fn, to: Create.self)(nil, service)
    else { return nil }
    handle = av
    var path = [CChar](repeating: 0, count: 4096)
    let port =
      IORegistryEntryGetPath(service, "IOService", &path) == 0
      ? DisplayRoute.port(in: String(cString: path)) : nil
    var identity: DisplayIdentity?
    if let copy = dlsym(library, "IOAVServiceCopyEDID") {
      var data: Unmanaged<CFData>?
      if unsafeBitCast(copy, to: CopyEDID.self)(av, &data) == 0, let data {
        identity = DisplayIdentity(edid: data.takeRetainedValue() as Data)
      }
    }
    route = DisplayRoute(port: port, identity: identity)
  }
  deinit { Unmanaged<AnyObject>.fromOpaque(handle).release() }
  static func external() -> [AVBus] {
    guard let io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else {
      return []
    }
    defer { dlclose(io) }
    var it: io_iterator_t = 0
    guard IOServiceGetMatchingServices(0, IOServiceMatching("DCPAVServiceProxy"), &it) == 0 else {
      return []
    }
    defer { IOObjectRelease(it) }
    var buses = [AVBus]()
    while case let s = IOIteratorNext(it), s != 0 {
      defer { IOObjectRelease(s) }
      guard
        IORegistryEntryCreateCFProperty(s, "Location" as CFString, nil, 0)?.takeRetainedValue()
          as? String == "External",
        let bus = AVBus(service: s, library: io)
      else { continue }
      buses.append(bus)
    }
    return buses
  }
}

struct ScreenDevice {
  var hardware: Hardware
  var key, name: String

  private static func info(_ id: UInt32) -> [String: Any] {
    typealias CopyInfo = @convention(c) (UInt32) -> Unmanaged<CFDictionary>?
    guard
      let core = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_NOW)
    else { return [:] }
    defer { dlclose(core) }
    guard let fn = dlsym(core, "CoreDisplay_DisplayCreateInfoDictionary") else { return [:] }
    return unsafeBitCast(fn, to: CopyInfo.self)(id)?.takeRetainedValue() as? [String: Any] ?? [:]
  }
  static func discover() -> [Self] {
    let screens = NSScreen.screens.compactMap { screen -> (UInt32, String)? in
      guard let id = (screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value
      else { return nil }
      return (id, CGDisplayIsBuiltin(id) != 0 ? "Built-in display" : screen.localizedName)
    }
    var eligible = [UInt32]()
    var routes = [DisplayRoute]()
    var keys = [UInt32: String]()
    var usedKeys = Set<String>()
    for (id, _) in screens where CGDisplayIsBuiltin(id) == 0 {
      let data = info(id)
      let identity = DisplayIdentity(
        CGDisplayVendorNumber(id), CGDisplayModelNumber(id), CGDisplaySerialNumber(id))
      keys[id] = identity.key
      if data["kCGDisplayIsVirtualDevice"] as? Bool == true
        || data["kCGDisplayIsAirPlay"] as? Bool == true
      {
        continue
      }
      let location = data["IODisplayLocation"] as? String ?? ""
      eligible.append(id)
      routes.append(DisplayRoute(port: DisplayRoute.port(in: location), identity: identity))
    }
    let buses = eligible.isEmpty ? [] : AVBus.external()
    let matches = DisplayRoute.match(screens: routes, buses: buses.map(\.route))
    return screens.map { id, name in
      let index = eligible.firstIndex(of: id)
      let bus = index.flatMap { matches[$0] }.map { buses[$0] }
      var key = keys[id] ?? "internal"
      if let base = keys[id],
        CGDisplaySerialNumber(id) == 0 || keys.values.filter({ $0 == base }).count > 1
      {
        let uuid = CGDisplayCreateUUIDFromDisplayID(id).map {
          CFUUIDCreateString(nil, $0.takeRetainedValue()) as String
        }
        key += "-" + (index.flatMap { routes[$0].port } ?? uuid ?? String(id))
      }
      if !usedKeys.insert(key).inserted { key += "-display-\(id)" }
      let duplicates = screens.filter { $0.1 == name }
      let suffix = duplicates.count > 1 ? " · \((duplicates.firstIndex{$0.0==id} ?? 0)+1)" : ""
      return Self(hardware: Hardware(id, bus: bus), key: key, name: name + suffix)
    }.sorted { !$0.hardware.builtIn && $1.hardware.builtIn }
  }
}
