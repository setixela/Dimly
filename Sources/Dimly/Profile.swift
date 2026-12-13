import Foundation

struct Profile: Codable {
    var enabled = false
    var minutes = [5,15,30]
    var limits = [55,35,20]
    var fade = 8
    func target(_ idle: Double, baseline: Int, paused: Bool) -> Int {
        guard enabled, !paused else {return baseline}
        return zip(minutes,limits).reduce(baseline) { value, stage in
            idle >= Double(stage.0*60) ? min(value,stage.1) : value
        }
    }
}
