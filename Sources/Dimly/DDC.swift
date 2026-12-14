import Foundation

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
  var choices: Bool { self == .color || self == .input }
  var picture: Bool { ![Control.brightness, .volume, .hours].contains(self) }
  func label(_ code: Int) -> String {
    let names: [Int: String] =
      self == .input
      ? [
        1: "VGA 1", 2: "VGA 2", 3: "DVI 1", 4: "DVI 2", 15: "DisplayPort 1", 16: "DisplayPort 2",
        17: "HDMI 1", 18: "HDMI 2", 27: "USB-C",
      ]
      : [
        1: "sRGB", 2: "Native", 3: "4000 K", 4: "5000 K", 5: "6500 K", 6: "7500 K", 7: "8200 K",
        8: "9300 K", 9: "10000 K", 10: "11500 K", 11: "User 1", 12: "User 2", 13: "User 3",
      ]
    return names[code] ?? String(format: self == .input ? "Input 0x%02X" : "Preset 0x%02X", code)
  }
  func canWrite(_ value: Int) -> Bool {
    self != .hours && (choices ? (1...255).contains(value) : (0...100).contains(value))
  }
  func decode(_ reply: [UInt8]) -> Int? { reading(reply)?.value }
  func reading(_ r: [UInt8]) -> (value: Int, maximum: Int)? {
    guard r.count == 11, r.prefix(4).elementsEqual([110, 136, 2, 0]), r[4] == rawValue,
      r.reduce(UInt8(0x50), ^) == 0
    else { return nil }
    let value = Int(r[8]) * 256 + Int(r[9])
    let maxValue = Int(r[6]) * 256 + Int(r[7])
    if choices { return (Int(r[9]), maxValue) }
    if self == .hours { return value < 65535 ? (value, maxValue) : nil }
    guard maxValue > 0, value <= maxValue else { return nil }
    return ((value * 100 + maxValue / 2) / maxValue, maxValue)
  }
  func encode(_ value: Int, maximum: Int, allowed: [Int]) -> Int? {
    guard canWrite(value) else { return nil }
    if choices { return allowed.contains(value) ? value : nil }
    guard (1...65535).contains(maximum) else { return nil }
    return (maximum * value + 50) / 100
  }
}

struct Capabilities {
  var supported = Set<Control>()
  var options = [Control: [Int]]()
  init?(_ text: String) {
    guard
      let start = text.range(of: #"\bvcp\s*\("#, options: [.regularExpression, .caseInsensitive])
    else { return nil }
    let chars = Array(text[start.upperBound...].utf8)
    var i = 0
    func space() { while i < chars.count && (chars[i] <= 32 || chars[i] == 44) { i += 1 } }
    func number() -> Int? {
      let first = i
      while i < chars.count && chars[i] != 40 && chars[i] != 41 && chars[i] > 32 && chars[i] != 44 {
        i += 1
      }
      return Int(String(decoding: chars[first..<i], as: UTF8.self), radix: 16)
    }
    while true {
      space()
      guard i < chars.count else { return nil }
      if chars[i] == 41 { break }
      guard let code = number() else { return nil }
      space()
      var values = [Int]()
      if i < chars.count && chars[i] == 40 {
        i += 1
        while true {
          space()
          guard i < chars.count else { return nil }
          if chars[i] == 41 {
            i += 1
            break
          }
          guard let n = number() else { return nil }
          if (1...255).contains(n), !values.contains(n) { values.append(n) }
        }
      }
      if let byte = UInt8(exactly: code), let key = Control(rawValue: byte) {
        supported.insert(key)
        if key.choices { options[key] = values }
      }
    }
    if supported.isEmpty { return nil }
  }

  static func load(fetch: (Int) -> [UInt8]?) -> Self? {
    var bytes = [UInt8]()
    while bytes.count < 4096 {
      let offset = bytes.count
      guard let r = fetch(offset), r.count >= 6, r[0] == 0x6e, r[1] & 128 != 0 else { return nil }
      let n = Int(r[1] & 127) + 3
      guard n >= 6, n <= r.count, r[2] == 0xe3, Int(r[3]) * 256 + Int(r[4]) == offset,
        r.prefix(n).reduce(UInt8(0x50), ^) == 0
      else { return nil }
      let part = r[5..<(n - 1)]
      bytes.append(contentsOf: part.prefix(while: { $0 != 0 }))
      if part.isEmpty || part.contains(0)
        || bytes.suffix(2) == [41, 41]
          && bytes.filter({ $0 == 40 }).count == bytes.filter({ $0 == 41 }).count
      {
        return Self(String(decoding: bytes, as: UTF8.self))
      }
    }
    return nil
  }
}
