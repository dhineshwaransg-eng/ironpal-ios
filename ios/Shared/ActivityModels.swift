import Foundation
import ActivityKit

/// Live Activity for a workout in progress: current exercise, set, rest countdown (Lock Screen + Dynamic Island).
struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var exercise: String
        var detail: String              // "Set 2 of 4 · 10 × 12.5 kg"
        var restStart: Date?
        var restEnd: Date?
        var nextUp: String?
        var doneSets: Int
        var totalSets: Int
    }
    var workoutTitle: String
    var startedAt: Date
    var accentHex: String
}

/// Live Activity for a fast.
struct FastActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable { var end: Date }
    var start: Date
    var targetHours: Double
    var accentHex: String
}
