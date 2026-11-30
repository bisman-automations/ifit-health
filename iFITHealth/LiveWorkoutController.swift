import Combine
import Foundation
import HealthKit
import IFitKit

/// Runs a live treadmill workout from the iPhone.
///
/// The iPhone holds the Bluetooth connection to the treadmill (Home
/// Assistant lets go of it for the duration). With an Apple Watch, the
/// workout runs on the watch, mirrored to the phone: the watch measures
/// heart rate and calories and the phone sends it the treadmill's distance.
/// Without one, the phone records the workout itself and estimates calories.
@MainActor
final class LiveWorkoutController: NSObject, ObservableObject {
    static let shared = LiveWorkoutController()

    enum Phase: Equatable {
        case idle
        case preparing(String)
        case running
        case ending
        case finished(String)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var startDate: Date?
    @Published private(set) var speedKph: Double = 0
    @Published private(set) var inclinePercent: Double?
    @Published private(set) var distanceKm: Double = 0
    @Published private(set) var elevationGainM: Double = 0
    @Published private(set) var heartRate: Double?
    @Published private(set) var activeEnergyKcal: Double?
    @Published private(set) var onWatch = false

    let treadmill = TreadmillClient()

    private let health = HealthStore.shared
    private let settings = AppSettings.shared

    private var kind: WorkoutKind = .walk
    private var releasedHoldEntity: String?
    private var haClient: HomeAssistantClient?

    // Watch
    private var mirrored: HKWorkoutSession?
    private var mirroredWaiter: CheckedContinuation<HKWorkoutSession, Error>?
    private var endedWaiter: CheckedContinuation<Void, Never>?
    private var lastSent = Date.distantPast

    private var treadmillChanges: AnyCancellable?

    // iPhone only
    private var builder: HKWorkoutBuilder?
    private var bodyMassKg: Double?
    private var intervalStart = Date()
    private var intervalStartKm = 0.0
    private var maxSpeedKph = 0.0
    private var lastDistanceKm = 0.0

    private override init() {
        super.init()
        // Redraw when the treadmill connection changes (e.g. it drops).
        treadmillChanges = treadmill.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    var isActive: Bool {
        switch phase {
        case .preparing, .running, .ending: true
        default: false
        }
    }

    /// Set at launch: the watch's workout session reaches the phone here.
    func installMirroringHandler() {
        health.store.workoutSessionMirroringStartHandler = { session in
            Task { @MainActor in
                LiveWorkoutController.shared.attach(mirrored: session)
            }
        }
    }

    // MARK: - Start

    func start() async {
        guard !isActive else { return }
        kind = settings.liveKind
        resetMetrics()
        do {
            try await health.requestAuthorization()
            let profile = try await takeOverFromHomeAssistant()

            phase = .preparing("Connecting to the treadmill…")
            treadmill.onTelemetry = { [weak self] state, km in
                self?.handle(state, distanceKm: km)
            }
            try await treadmill.connect(profile: profile)

            if settings.useWatch, await startOnWatch() {
                onWatch = true
            } else {
                try await startOnPhone()
            }
            startDate = Date()
            phase = .running
        } catch {
            treadmill.disconnect()
            await giveBackToHomeAssistant()
            phase = .failed(error.localizedDescription)
        }
    }

    /// Release Home Assistant's connection; returns the model to use.
    private func takeOverFromHomeAssistant() async throws -> TreadmillProfile {
        var model = settings.modelOverride
        if settings.isHomeAssistantConfigured {
            phase = .preparing("Asking Home Assistant to let go of the treadmill…")
            let client = try HomeAssistantClient.fromSettings(settings)
            haClient = client
            if let treadmill = try await client.treadmills(includeSamples: false).first {
                model = model ?? treadmill.model
                if treadmill.holdConnection, let entity = treadmill.holdConnectionEntityId {
                    try await client.setHoldConnection(entityId: entity, on: false)
                    releasedHoldEntity = entity
                    // Give the treadmill a moment to start advertising again.
                    try await Task.sleep(for: .seconds(2))
                }
            }
        }
        return model.flatMap(TreadmillProfile.named) ?? .fallback
    }

    private func giveBackToHomeAssistant() async {
        guard let entity = releasedHoldEntity, let client = haClient else { return }
        releasedHoldEntity = nil
        try? await client.setHoldConnection(entityId: entity, on: true)
    }

    private func startOnWatch() async -> Bool {
        phase = .preparing("Starting the workout on Apple Watch…")
        do {
            try await health.store.startWatchApp(toHandle: kind.configuration)
            mirrored = try await withCheckedThrowingContinuation { continuation in
                mirroredWaiter = continuation
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(15))
                    self?.mirroredWaiter?.resume(throwing: CancellationError())
                    self?.mirroredWaiter = nil
                }
            }
            return true
        } catch {
            return false
        }
    }

    private func attach(mirrored session: HKWorkoutSession) {
        session.delegate = self
        if let waiter = mirroredWaiter {
            mirroredWaiter = nil
            waiter.resume(returning: session)
        } else {
            mirrored = session
            onWatch = true
        }
    }

    private func startOnPhone() async throws {
        phase = .preparing("Starting the workout…")
        bodyMassKg = await health.latestBodyMassKg()
        let builder = HKWorkoutBuilder(
            healthStore: health.store,
            configuration: kind.configuration,
            device: .local()
        )
        let now = Date()
        try await builder.beginCollection(at: now)
        self.builder = builder
        intervalStart = now
        intervalStartKm = 0
    }

    // MARK: - Telemetry

    private func handle(_ state: TreadmillState, distanceKm km: Double) {
        guard phase == .running else { return }
        let step = max(km - lastDistanceKm, 0)
        if let incline = state.inclinePercent, incline > 0 {
            elevationGainM += step * 1000 * incline / 100
        }
        lastDistanceKm = km
        speedKph = state.speedKph
        inclinePercent = state.inclinePercent
        distanceKm = km
        maxSpeedKph = max(maxSpeedKph, state.speedKph)

        if let mirrored {
            // About once a second is plenty for the watch.
            guard Date().timeIntervalSince(lastSent) >= 1 else { return }
            lastSent = Date()
            let message = LiveMessage.telemetry(
                speedKph: state.speedKph,
                inclinePercent: state.inclinePercent,
                distanceKm: km
            )
            Task {
                try? await mirrored.sendToRemoteWorkoutSession(data: message.encoded())
            }
        } else if Date().timeIntervalSince(intervalStart) >= 10 {
            flushInterval(until: Date())
        }
    }

    /// iPhone only: add the samples since the last flush.
    private func flushInterval(until end: Date) {
        guard let builder, end > intervalStart else { return }
        let samples = IntervalSamples.make(
            start: intervalStart,
            end: end,
            distanceKm: distanceKm - intervalStartKm,
            speedKph: speedKph,
            inclinePercent: inclinePercent,
            kind: kind,
            bodyMassKg: bodyMassKg
        )
        if let energy = samples.compactMap({ $0 as? HKQuantitySample })
            .first(where: { $0.quantityType == HealthTypes.activeEnergy }) {
            activeEnergyKcal = (activeEnergyKcal ?? 0) + energy.quantity.doubleValue(for: .kilocalorie())
        }
        intervalStart = end
        intervalStartKm = distanceKm
        if !samples.isEmpty {
            Task { try? await builder.addSamples(samples) }
        }
    }

    // MARK: - End

    func end() async {
        guard phase == .running || phase == .ending else { return }
        phase = .ending
        if let mirrored {
            try? await mirrored.sendToRemoteWorkoutSession(data: LiveMessage.end.encoded())
            await waitForWatchToSave()
        } else {
            await finishOnPhone()
        }
        await finishUp(message: onWatch ? "Saved to Apple Health from your Apple Watch." : "Saved to Apple Health.")
    }

    private func waitForWatchToSave() async {
        await withCheckedContinuation { continuation in
            endedWaiter = continuation
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(20))
                self?.endedWaiter?.resume()
                self?.endedWaiter = nil
            }
        }
    }

    private func finishOnPhone() async {
        guard let builder else { return }
        let end = Date()
        flushInterval(until: end)
        let duration = end.timeIntervalSince(startDate ?? end)
        do {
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
            try await builder.endCollection(at: end)
            _ = try await builder.finishWorkout()
        } catch {
            phase = .failed("Couldn't save the workout: \(error.localizedDescription)")
        }
        self.builder = nil
    }

    private func finishUp(message: String) async {
        treadmill.disconnect()
        await giveBackToHomeAssistant()
        mirrored = nil
        builder = nil
        if case .failed = phase { return }
        phase = .finished(message)
    }

    /// The watch ended the workout itself.
    private func watchEnded() {
        if let waiter = endedWaiter {
            endedWaiter = nil
            waiter.resume()
        } else if phase == .running {
            Task { await finishUp(message: "Saved to Apple Health from your Apple Watch.") }
        }
    }

    func dismissResult() {
        if !isActive { phase = .idle }
    }

    private func resetMetrics() {
        startDate = nil
        speedKph = 0
        inclinePercent = nil
        distanceKm = 0
        lastDistanceKm = 0
        elevationGainM = 0
        maxSpeedKph = 0
        heartRate = nil
        activeEnergyKcal = nil
        onWatch = false
        mirrored = nil
        builder = nil
    }
}

// MARK: - Mirrored session from the watch

extension LiveWorkoutController: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        guard toState == .ended || toState == .stopped else { return }
        Task { @MainActor in self.watchEnded() }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in self.watchEnded() }
    }

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didReceiveDataFromRemoteWorkoutSession data: [Data]
    ) {
        let messages = data.compactMap(LiveMessage.decode)
        Task { @MainActor in
            for message in messages {
                switch message {
                case let .metrics(heartRate, energy):
                    if let heartRate { self.heartRate = heartRate }
                    if let energy { self.activeEnergyKcal = energy }
                case .ended:
                    self.watchEnded()
                case .telemetry, .end:
                    break
                }
            }
        }
    }

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didDisconnectFromRemoteDeviceWithError error: Error?
    ) {
        // A brief disconnect isn't the end of the workout: the watch keeps
        // recording. Only stop waiting if the phone was already ending it.
        Task { @MainActor in
            if let waiter = self.endedWaiter {
                self.endedWaiter = nil
                waiter.resume()
            }
        }
    }
}
