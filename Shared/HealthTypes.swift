import HealthKit

/// HealthKit types and units this app uses, on both iPhone and Watch.
enum HealthTypes {
    static let distance = HKQuantityType(.distanceWalkingRunning)
    static let activeEnergy = HKQuantityType(.activeEnergyBurned)
    static let runningSpeed = HKQuantityType(.runningSpeed)
    static let heartRate = HKQuantityType(.heartRate)
    static let bodyMass = HKQuantityType(.bodyMass)

    static let kilometers = HKUnit.meterUnit(with: .kilo)
    static let metersPerSecond = HKUnit.meter().unitDivided(by: .second())
    static let beatsPerMinute = HKUnit.count().unitDivided(by: .minute())

    static var share: Set<HKSampleType> {
        [HKObjectType.workoutType(), distance, activeEnergy, runningSpeed, heartRate]
    }

    static var read: Set<HKObjectType> {
        [HKObjectType.workoutType(), distance, activeEnergy, heartRate, bodyMass]
    }

    /// Metadata key on every workout this app saves (value "live" or
    /// "imported"), so imports can skip time already covered by a live one.
    static let appMetadataKey = "TreadmillHealthlink"
}
