import HealthKit

/// The Health samples for one stretch of a treadmill workout.
enum IntervalSamples {
    static func make(
        start: Date,
        end: Date,
        distanceKm: Double,
        speedKph: Double,
        inclinePercent: Double?,
        kind: WorkoutKind,
        bodyMassKg: Double?
    ) -> [HKSample] {
        var samples: [HKSample] = []
        if distanceKm > 0 {
            samples.append(HKQuantitySample(
                type: HealthTypes.distance,
                quantity: HKQuantity(unit: HealthTypes.kilometers, doubleValue: distanceKm),
                start: start,
                end: end
            ))
        }
        if let bodyMassKg {
            let kcal = EnergyEstimator.activeKcal(
                speedKph: speedKph,
                inclinePercent: inclinePercent,
                seconds: end.timeIntervalSince(start),
                bodyMassKg: bodyMassKg,
                kind: kind
            )
            if kcal > 0 {
                samples.append(HKQuantitySample(
                    type: HealthTypes.activeEnergy,
                    quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal),
                    start: start,
                    end: end
                ))
            }
        }
        if kind == .run, speedKph > 0 {
            samples.append(HKQuantitySample(
                type: HealthTypes.runningSpeed,
                quantity: HKQuantity(unit: HealthTypes.metersPerSecond, doubleValue: speedKph / 3.6),
                start: start,
                end: start
            ))
        }
        return samples
    }
}
