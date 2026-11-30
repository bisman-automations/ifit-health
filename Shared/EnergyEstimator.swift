import Foundation

/// Active energy for treadmill exercise from the ACSM metabolic equations.
///
/// Used when no Apple Watch measures it (workouts imported from Home
/// Assistant, live workouts on the iPhone alone):
///
/// - walking: VO2 = 0.1·v + 1.8·v·grade + 3.5 ml/kg/min
/// - running: VO2 = 0.2·v + 0.9·v·grade + 3.5 ml/kg/min
///
/// with v in m/min and grade as a fraction. Active energy leaves out the
/// resting 3.5, at about 5 kcal per litre of oxygen.
enum EnergyEstimator {
    static func activeKcal(
        speedKph: Double,
        inclinePercent: Double?,
        seconds: Double,
        bodyMassKg: Double,
        kind: WorkoutKind
    ) -> Double {
        guard speedKph > 0, seconds > 0, bodyMassKg > 0 else { return 0 }
        let metersPerMinute = speedKph * 1000 / 60
        let grade = max(inclinePercent ?? 0, 0) / 100
        let activeVO2: Double = switch kind {
        case .walk: 0.1 * metersPerMinute + 1.8 * metersPerMinute * grade
        case .run: 0.2 * metersPerMinute + 0.9 * metersPerMinute * grade
        }
        let litresO2 = activeVO2 * bodyMassKg / 1000 * seconds / 60
        return litresO2 * 5
    }
}
