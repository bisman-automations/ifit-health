import Foundation

/// Messages between the iPhone and the Apple Watch during a live workout,
/// sent over the mirrored HKWorkoutSession.
enum LiveMessage: Codable, Equatable {
    /// iPhone → Watch: the latest treadmill reading.
    case telemetry(speedKph: Double, inclinePercent: Double?, distanceKm: Double)
    /// iPhone → Watch: the user ended the workout on the phone.
    case end
    /// Watch → iPhone: live metrics measured by the watch.
    case metrics(heartRate: Double?, activeEnergyKcal: Double?)
    /// Watch → iPhone: the watch ended (and saved) the workout.
    case ended

    func encoded() throws -> Data { try JSONEncoder().encode(self) }

    static func decode(_ data: Data) -> LiveMessage? {
        try? JSONDecoder().decode(LiveMessage.self, from: data)
    }
}
