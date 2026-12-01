import HealthKit

/// Treadmill workouts are saved as an indoor walk or run.
enum WorkoutKind: String, CaseIterable, Identifiable, Codable {
    case walk
    case run

    var id: String { rawValue }

    var title: String {
        switch self {
        case .walk: "Walk"
        case .run: "Run"
        }
    }

    var activityType: HKWorkoutActivityType {
        switch self {
        case .walk: .walking
        case .run: .running
        }
    }

    /// Walking above about 6.5 km/h (4 mph) is usually a run.
    static func guess(averageSpeedKph: Double) -> WorkoutKind {
        averageSpeedKph >= 6.5 ? .run : .walk
    }

    var configuration: HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = activityType
        configuration.locationType = .indoor
        return configuration
    }
}

/// Metadata keys this app writes.
enum HealthMetadata {
    /// Prefix of the sync identifier for workouts imported from Home Assistant,
    /// followed by the Home Assistant session id.
    static let importedPrefix = "treadlink-ha-"
    /// Prefix of the sync identifier for live workouts.
    static let livePrefix = "treadlink-live-"
}
