import Foundation
import HealthKit

/// Saving treadmill workouts to Apple Health.
@MainActor
final class HealthStore {
    static let shared = HealthStore()

    let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func requestAuthorization() async throws {
        try await store.requestAuthorization(toShare: HealthTypes.share, read: HealthTypes.read)
    }

    /// The most recent body weight in Health, for calorie estimates.
    func latestBodyMassKg() async -> Double? {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HealthTypes.bodyMass)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1
        )
        let samples = try? await descriptor.result(for: store)
        return samples?.first?.quantity.doubleValue(for: .gramUnit(with: .kilo))
    }

    /// Whether a workout saved by this app (iPhone or Watch) overlaps the range.
    func hasOwnWorkout(overlapping start: Date, _ end: Date) async throws -> Bool {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: start, end: end, options: []),
            HKQuery.predicateForObjects(withMetadataKey: HealthTypes.appMetadataKey),
        ])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [],
            limit: 1
        )
        let found = try await descriptor.result(for: store)
        return !found.isEmpty
    }

    /// Home Assistant session IDs of every imported workout still in Health.
    ///
    /// Needs read access to workouts. Without it the result is empty, and a
    /// re-save is still harmless: each import carries a sync identifier, so
    /// Health keeps one copy.
    func importedSessionIDs() async throws -> Set<String> {
        let predicate = HKQuery.predicateForObjects(
            withMetadataKey: HealthTypes.appMetadataKey,
            allowedValues: ["imported"]
        )
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: []
        )
        let workouts = try await descriptor.result(for: store)
        return Set(workouts.compactMap { $0.metadata?[HKMetadataKeyExternalUUID] as? String })
    }

    /// Save a workout Home Assistant recorded.
    func saveImported(_ session: HASession, treadmillName: String) async throws {
        let kind = WorkoutKind.guess(averageSpeedKph: session.avgSpeedKph)
        let bodyMass = await latestBodyMassKg()
        let builder = HKWorkoutBuilder(healthStore: store, configuration: kind.configuration, device: .local())
        try await builder.beginCollection(at: session.start)

        var samples: [HKSample] = []
        let points = (session.samples ?? []).compactMap(SamplePoint.init)
        // Close the last interval at the end of the workout.
        let closing = SamplePoint(
            offset: session.end.timeIntervalSince(session.start),
            speedKph: points.last?.speedKph ?? session.avgSpeedKph,
            inclinePercent: points.last?.inclinePercent,
            distanceKm: session.distanceKm
        )
        let series = points.isEmpty
            ? [SamplePoint(offset: 0, speedKph: session.avgSpeedKph, inclinePercent: nil, distanceKm: 0), closing]
            : points + [closing]
        for (from, to) in zip(series, series.dropFirst()) where to.offset > from.offset {
            let start = session.start.addingTimeInterval(from.offset)
            let end = session.start.addingTimeInterval(to.offset)
            samples += IntervalSamples.make(
                start: start,
                end: end,
                distanceKm: to.distanceKm - from.distanceKm,
                speedKph: from.speedKph,
                inclinePercent: from.inclinePercent,
                kind: kind,
                bodyMassKg: bodyMass
            )
        }
        if !samples.isEmpty {
            try await builder.addSamples(samples)
        }

        try await builder.addMetadata([
            HKMetadataKeyIndoorWorkout: true,
            HKMetadataKeySyncIdentifier: HealthMetadata.importedPrefix + session.id,
            HKMetadataKeySyncVersion: 1,
            HKMetadataKeyExternalUUID: session.id,
            HKMetadataKeyAverageSpeed: HKQuantity(unit: HealthTypes.metersPerSecond, doubleValue: session.avgSpeedKph / 3.6),
            HKMetadataKeyMaximumSpeed: HKQuantity(unit: HealthTypes.metersPerSecond, doubleValue: session.maxSpeedKph / 3.6),
            HKMetadataKeyElevationAscended: HKQuantity(unit: .meter(), doubleValue: session.elevationGainM),
            HealthTypes.appMetadataKey: "imported",
            "TreadmillHealthlinkTreadmill": treadmillName,
        ])
        try await builder.endCollection(at: session.end)
        _ = try await builder.finishWorkout()
    }
}

/// One stored sample from Home Assistant.
struct SamplePoint {
    let offset: TimeInterval
    let speedKph: Double
    let inclinePercent: Double?
    let distanceKm: Double

    init(offset: TimeInterval, speedKph: Double, inclinePercent: Double?, distanceKm: Double) {
        self.offset = offset
        self.speedKph = speedKph
        self.inclinePercent = inclinePercent
        self.distanceKm = distanceKm
    }

    /// From `[offset, speed, incline or null, distance]`.
    init?(_ raw: [Double?]) {
        guard raw.count >= 4, let offset = raw[0], let speed = raw[1], let distance = raw[3] else {
            return nil
        }
        self.init(offset: offset, speedKph: speed, inclinePercent: raw[2], distanceKm: distance)
    }
}
