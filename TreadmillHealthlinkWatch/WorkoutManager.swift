import Foundation
import HealthKit

/// Runs the treadmill workout on the watch.
///
/// The iPhone starts it (HKHealthStore.startWatchApp) and follows the
/// treadmill's speed (from Home Assistant). The watch measures heart rate and
/// calories; distance comes from the treadmill via the phone, so the
/// watch's own distance estimate is switched off.
@MainActor
final class WorkoutManager: NSObject, ObservableObject {
    static let shared = WorkoutManager()

    @Published private(set) var isRunning = false
    @Published private(set) var startDate: Date?
    @Published private(set) var speedKph: Double = 0
    @Published private(set) var distanceKm: Double = 0
    @Published private(set) var heartRate: Double?
    @Published private(set) var activeEnergyKcal: Double?
    @Published private(set) var lastSaved: Date?

    let store = HKHealthStore()

    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var kind: WorkoutKind = .walk
    private var lastDistanceKm = 0.0
    private var lastTelemetry: Date?
    private var elevationGainM = 0.0
    private var maxSpeedKph = 0.0
    private var lastMetricsSent = Date.distantPast

    func requestAuthorization() async {
        try? await store.requestAuthorization(toShare: HealthTypes.share, read: HealthTypes.read)
    }

    /// Called when the iPhone launches the watch app for a workout.
    func start(configuration: HKWorkoutConfiguration) async {
        guard session == nil else { return }
        kind = configuration.activityType == .running ? .run : .walk
        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            let source = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
            // The treadmill knows the distance; the wrist would only guess.
            source.disableCollection(for: HealthTypes.distance)
            builder.dataSource = source
            session.delegate = self
            builder.delegate = self
            self.session = session
            self.builder = builder
            resetMetrics()

            let now = Date()
            session.startActivity(with: now)
            try await builder.beginCollection(at: now)
            try await session.startMirroringToCompanionDevice()
            startDate = now
            isRunning = true
        } catch {
            session?.end()
            reset()
        }
    }

    /// End the workout from the watch.
    func end() {
        if session == nil, isRunning {
            // Demo screen: nothing to save.
            isRunning = false
            startDate = nil
            return
        }
        session?.end()
    }

    /// For the App Store screenshots (`-demoMode YES`): a workout in progress
    /// with sample values. No workout session runs and nothing is saved.
    func showDemo() {
        guard session == nil else { return }
        startDate = Date().addingTimeInterval(-(18 * 60 + 42))
        speedKph = 6.2
        distanceKm = 1.84
        heartRate = 128
        activeEnergyKcal = 96
        isRunning = true
    }

    // MARK: - From the phone

    fileprivate func receive(_ message: LiveMessage) {
        switch message {
        case let .telemetry(speed, incline, km):
            addTreadmillDistance(speedKph: speed, inclinePercent: incline, distanceKm: km)
        case .end:
            end()
        case .metrics, .ended:
            break
        }
    }

    private func addTreadmillDistance(speedKph: Double, inclinePercent: Double?, distanceKm km: Double) {
        guard let builder, isRunning else { return }
        let now = Date()
        let from = lastTelemetry ?? startDate ?? now
        let step = km - lastDistanceKm
        self.speedKph = speedKph
        maxSpeedKph = max(maxSpeedKph, speedKph)
        distanceKm = km
        lastTelemetry = now
        guard step > 0, now > from else {
            lastDistanceKm = max(lastDistanceKm, km)
            return
        }
        lastDistanceKm = km
        if let incline = inclinePercent, incline > 0 {
            elevationGainM += step * 1000 * incline / 100
        }
        // Calories come from the watch, so no body mass: only distance and speed.
        let samples = IntervalSamples.make(
            start: from,
            end: now,
            distanceKm: step,
            speedKph: speedKph,
            inclinePercent: inclinePercent,
            kind: kind,
            bodyMassKg: nil
        )
        Task { try? await builder.addSamples(samples) }
    }

    // MARK: - Finishing

    private func finish(at date: Date) async {
        guard let builder else { return }
        isRunning = false
        let duration = date.timeIntervalSince(startDate ?? date)
        do {
            try await builder.endCollection(at: date)
            try await builder.addMetadata([
                HKMetadataKeyIndoorWorkout: true,
                HKMetadataKeySyncIdentifier: HealthMetadata.livePrefix + UUID().uuidString,
                HKMetadataKeySyncVersion: 1,
                HKMetadataKeyAverageSpeed: HKQuantity(
                    unit: HealthTypes.metersPerSecond,
                    doubleValue: duration > 0 ? distanceKm * 1000 / duration : 0
                ),
                HKMetadataKeyMaximumSpeed: HKQuantity(unit: HealthTypes.metersPerSecond, doubleValue: maxSpeedKph / 3.6),
                HKMetadataKeyElevationAscended: HKQuantity(unit: .meter(), doubleValue: elevationGainM),
                HealthTypes.appMetadataKey: "live",
            ])
            _ = try await builder.finishWorkout()
            lastSaved = date
        } catch {
            // Nothing to retry here; the phone shows that the workout ended.
        }
        if let data = try? LiveMessage.ended.encoded() {
            try? await session?.sendToRemoteWorkoutSession(data: data)
        }
        reset()
    }

    private func sendMetrics() {
        guard let session, Date().timeIntervalSince(lastMetricsSent) >= 2 else { return }
        lastMetricsSent = Date()
        let message = LiveMessage.metrics(heartRate: heartRate, activeEnergyKcal: activeEnergyKcal)
        Task {
            if let data = try? message.encoded() {
                try? await session.sendToRemoteWorkoutSession(data: data)
            }
        }
    }

    private func resetMetrics() {
        startDate = nil
        speedKph = 0
        distanceKm = 0
        heartRate = nil
        activeEnergyKcal = nil
        lastDistanceKm = 0
        lastTelemetry = nil
        elevationGainM = 0
        maxSpeedKph = 0
    }

    private func reset() {
        session = nil
        builder = nil
        isRunning = false
    }
}

extension WorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        guard toState == .ended else { return }
        Task { @MainActor in await self.finish(at: date) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in await self.finish(at: Date()) }
    }

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didReceiveDataFromRemoteWorkoutSession data: [Data]
    ) {
        let messages = data.compactMap(LiveMessage.decode)
        Task { @MainActor in
            messages.forEach(self.receive)
        }
    }
}

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(
        _ workoutBuilder: HKLiveWorkoutBuilder,
        didCollectDataOf collectedTypes: Set<HKSampleType>
    ) {
        let heartRate = workoutBuilder.statistics(for: HealthTypes.heartRate)?
            .mostRecentQuantity()?.doubleValue(for: HealthTypes.beatsPerMinute)
        let energy = workoutBuilder.statistics(for: HealthTypes.activeEnergy)?
            .sumQuantity()?.doubleValue(for: .kilocalorie())
        Task { @MainActor in
            if let heartRate { self.heartRate = heartRate }
            if let energy { self.activeEnergyKcal = energy }
            self.sendMetrics()
        }
    }
}
