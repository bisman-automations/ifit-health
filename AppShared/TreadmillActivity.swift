import ActivityKit
import Foundation

/// The Live Activity shown on the Lock Screen and in the Dynamic Island
/// during a live workout. Shared by the app (which starts and updates it)
/// and the widget extension (which draws it).
struct TreadmillActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var speedKph: Double
        var distanceKm: Double
        var inclinePercent: Double?
        var heartRate: Double?
        /// Set once the workout has been saved, for the final view.
        var finished = false
    }

    /// "Walk" or "Run".
    var kind: String
    var startDate: Date
}
