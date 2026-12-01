import Foundation
import HealthKit

/// Runs a live treadmill workout from the iPhone.
///
/// Speed and incline come from the Treadmill Mgmt integration's entities,
/// over Home Assistant's WebSocket API (the treadmill sends them to Home
/// Assistant with the TreadLink Console app); distance is worked out here
/// from the speed, every second.
/// With an Apple Watch, the workout runs on the watch, mirrored to the
/// phone: the watch measures heart rate and calories and the phone sends it
/// the treadmill's distance. Without one, the phone records the workout
/// itself and estimates calories.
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
    /// Set when the treadmill's data stops arriving mid-workout.
    @Published private(set) var feedProblem: String?

    private let health = HealthStore.shared
    private let settings = AppSettings.shared
    private let liveActivity = TreadmillLiveActivity()

    private var kind: WorkoutKind = .walk
    private var feedTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var lastReading: Date?
    private var lastTick: Date?
    private var firstReading: CheckedContinuation<Void, Error>?

    // Watch
    private var mirrored: HKWorkoutSession?
    private var mirroredWaiter: CheckedContinuation<HKWorkoutSession, Error>?
    private var endedWaiter: CheckedContinuation<Void, Never>?

    // iPhone only
    private var builder: HKWorkoutBuilder?
    private var bodyMassKg: Double?
    private var intervalStart = Date()
    private var intervalStartKm = 0.0
    private var maxSpeedKph = 0.0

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
        if settings.isDemo {
            startDemo()
            return
        }
        do {
            try await health.requestAuthorization()
            phase = .preparing("Waiting for the treadmill…")
            try await startFeed()
            try await waitForFirstReading()

            if settings.useWatch, await startOnWatch() {
                onWatch = true
            } else {
                try await startOnPhone()
            }
            startDate = Date()
            lastTick = startDate
            phase = .running
            liveActivity.start(kind: kind.title, startDate: startDate ?? Date(), state: activityState())
            startTicking()
        } catch {
            stopFeed()
            phase = .failed(error.localizedDescription)
        }
    }

    private enum Feed { case speed, incline, heartRate }

    /// Demo mode: a simulated treadmill, nothing saved to Apple Health.
    private var isDemoWorkout = false

    private func startDemo() {
        isDemoWorkout = true
        onWatch = false
        let started = Date()
        startDate = started
        lastTick = started
        feedTask = Task { [weak self] in
            while !Task.isCancelled {
                let sample = DemoData.live(elapsed: Date().timeIntervalSince(started))
                self?.received(.speed, sample.speedKph)
                self?.received(.incline, sample.inclinePercent)
                self?.received(.heartRate, sample.heartRate)
                try? await Task.sleep(for: .seconds(1))
            }
        }
        phase = .running
        liveActivity.start(kind: kind.title, startDate: started, state: activityState())
        startTicking()
    }

    private func startFeed() async throws {
        let client = try await HomeAssistantClient.fromSettings(settings)
        feedTask = Task { [weak self] in
            await self?.followHomeAssistant(client)
        }
    }

    private func followHomeAssistant(_ client: HomeAssistantClient) async {
        do {
            guard let treadmill = try await client.treadmills(includeSamples: false).first else {
                fail(waiting: LiveError.noTreadmillInHomeAssistant)
                return
            }
            let entities = treadmill.entities
            var feeds: [String: Feed] = [:]
            if let id = entities.speed { feeds[id] = .speed }
            if let id = entities.incline { feeds[id] = .incline }
            if let id = entities.heartRate { feeds[id] = .heartRate }
            var units: [String: String] = [:]
            for try await update in client.states(of: Array(feeds.keys)) {
                if let unit = update.unit { units[update.entityId] = unit }
                guard let feed = feeds[update.entityId], let value = Double(update.state) else { continue }
                switch feed {
                case .speed:
                    // The Speed sensor is in whatever unit the user picked.
                    received(.speed, Self.kph(value, unit: units[update.entityId]))
                case .incline: received(.incline, value)
                case .heartRate: received(.heartRate, value)
                }
            }
        } catch {
            fail(waiting: error)
        }
    }

    /// km/h from a speed in Home Assistant's unit (km/h when unknown).
    static func kph(_ value: Double, unit: String?) -> Double {
        switch unit {
        case "mph": value * 1.609344
        case "m/s": value * 3.6
        case "ft/s": value * 1.09728
        case "kn": value * 1.852
        default: value
        }
    }

    private func received(_ feed: Feed, _ value: Double) {
        switch feed {
        case .speed: speedKph = value
        case .incline: inclinePercent = value
        case .heartRate where !onWatch: heartRate = value
        case .heartRate: break
        }
        lastReading = Date()
        feedProblem = nil
        if let waiter = firstReading, feed == .speed {
            firstReading = nil
            waiter.resume()
        }
    }

    private func waitForFirstReading() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            firstReading = continuation
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(20))
                guard let self, let waiter = self.firstReading else { return }
                self.firstReading = nil
                waiter.resume(throwing: LiveError.homeAssistantNotReceiving)
            }
        }
    }

    private func fail(waiting error: Error) {
        if let waiter = firstReading {
            firstReading = nil
            waiter.resume(throwing: error)
        } else if phase == .running {
            feedProblem = error.localizedDescription
        }
    }

    private func stopFeed() {
        feedTask?.cancel()
        feedTask = nil
        tickTask?.cancel()
        tickTask = nil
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

    // MARK: - Every second

    private func startTicking() {
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.tick()
            }
        }
    }

    private func tick() {
        guard phase == .running else { return }
        let now = Date()
        if let lastReading, now.timeIntervalSince(lastReading) > 30 {
            feedProblem = "No data from the treadmill for 30 seconds."
            speedKph = 0
        }
        let step = speedKph * now.timeIntervalSince(lastTick ?? now) / 3600
        lastTick = now
        if let incline = inclinePercent, incline > 0 {
            elevationGainM += step * 1000 * incline / 100
        }
        distanceKm += step
        maxSpeedKph = max(maxSpeedKph, speedKph)
        liveActivity.update(activityState())

        if let mirrored {
            let message = LiveMessage.telemetry(
                speedKph: speedKph,
                inclinePercent: inclinePercent,
                distanceKm: distanceKm
            )
            Task {
                try? await mirrored.sendToRemoteWorkoutSession(data: message.encoded())
            }
        } else if now.timeIntervalSince(intervalStart) >= 10 {
            flushInterval(until: now)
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
        tickTask?.cancel()
        tickTask = nil
        if isDemoWorkout {
            isDemoWorkout = false
            finishUp(message: "Demo workout ended. Nothing was saved to Apple Health.")
            return
        }
        if let mirrored {
            try? await mirrored.sendToRemoteWorkoutSession(data: LiveMessage.end.encoded())
            await waitForWatchToSave()
        } else {
            await finishOnPhone()
        }
        finishUp(message: onWatch ? "Saved to Apple Health from your Apple Watch." : "Saved to Apple Health.")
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

    private func activityState(finished: Bool = false) -> TreadmillActivityAttributes.ContentState {
        TreadmillActivityAttributes.ContentState(
            speedKph: finished ? 0 : speedKph,
            distanceKm: distanceKm,
            inclinePercent: inclinePercent,
            heartRate: heartRate,
            finished: finished
        )
    }

    private func finishUp(message: String) {
        if case .failed = phase {
            liveActivity.end(nil)
        } else {
            liveActivity.end(activityState(finished: true))
        }
        stopFeed()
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
            finishUp(message: "Saved to Apple Health from your Apple Watch.")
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
        elevationGainM = 0
        maxSpeedKph = 0
        heartRate = nil
        activeEnergyKcal = nil
        onWatch = false
        feedProblem = nil
        lastReading = nil
        lastTick = nil
        mirrored = nil
        builder = nil
    }
}

enum LiveError: LocalizedError {
    case homeAssistantNotReceiving
    case noTreadmillInHomeAssistant

    var errorDescription: String? {
        switch self {
        case .homeAssistantNotReceiving:
            "Home Assistant isn't receiving data from the treadmill. Check it's on and the TreadLink Console app on the treadmill shows it's sending."
        case .noTreadmillInHomeAssistant:
            "No treadmill is set up in the Treadmill Mgmt integration."
        }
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
