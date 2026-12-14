import Foundation

struct Profile: Codable {
    var enabled = false
    var minutes = [5.0, 15, 30]
    var limits = [55,35,20]
    var fade = 8
    func target(_ idle: Double, baseline: Int, paused: Bool) -> Int {
        guard enabled, !paused else {return baseline}
        return zip(minutes,limits).reduce(baseline) { value, stage in
            idle >= stage.0 * 60 ? min(value,stage.1) : value
        }
    }
}

enum IdleTime {
    static func ticks(_ text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ":", omittingEmptySubsequences: false)
        let minutes: Double
        if parts.count == 2, let whole = Int(parts[0]), whole >= 0,
           parts[1].count == 2, let seconds = Int(parts[1]), (0..<60).contains(seconds) {
            minutes = Double(whole) + Double(seconds) / 60
        } else if parts.count == 1, let value = Double(parts[0].replacingOccurrences(of: ",", with: ".")) {
            minutes = value
        } else {
            return nil
        }
        guard minutes.isFinite, minutes > 0 else { return nil }
        return max(1, Int((min(minutes, 240) * 2).rounded()))
    }

    static func display(_ ticks: Int) -> String {
        ticks.isMultiple(of: 2) ? String(ticks / 2) : "\(ticks / 2).5"
    }
}
