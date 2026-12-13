import Foundation

struct Preset: Codable, Identifiable, Equatable {
  var name: String
  var brightness: Int
  var contrast: Int?
  var sharpness: Int?
  var id: String { name }
}

struct AppRule: Codable, Identifiable {
  var id: String
  var name: String
  // No limit means keep the display at its normal level.
  var limit: Int?
}

struct Automation: Codable {
  var saved = [
    Preset(name: "Work", brightness: 60), Preset(name: "Night", brightness: 20),
    Preset(name: "Cinema", brightness: 85),
  ]
  var rules = [AppRule]()
  var evening = false
  var start = 22
  var end = 7
  var cap = 35
  var remind = false

  func isNight(_ hour: Int) -> Bool {
    guard evening else { return false }
    return start < end ? (start..<end).contains(hour) : hour >= start || hour < end
  }

  func target(profile: Profile, baseline: Int, idle: Double, paused: Bool, hour: Int, app: String?)
    -> Int
  {
    if paused { return baseline }
    let ceiling = isNight(hour) ? min(baseline, cap) : baseline
    if let rule = rules.first(where: { $0.id == app }) {
      guard let limit = rule.limit else { return ceiling }
      return min(ceiling, limit)
    }
    return profile.target(idle, baseline: ceiling, paused: false)
  }
}
