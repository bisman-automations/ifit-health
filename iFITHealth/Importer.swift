import BackgroundTasks
import Foundation

/// A workout Home Assistant recorded, and on which treadmill.
struct RecordedWorkout: Identifiable {
    let treadmill: String
    let session: HASession

    var id: String { session.id }
}

/// Copies workouts Home Assistant recorded into Apple Health.
@MainActor
final class Importer: ObservableObject {
    static let shared = Importer()
    static let backgroundTaskID = "com.bismanautomations.ifithealth.import"

    @Published private(set) var isImporting = false
    @Published private(set) var lastMessage: String?
    /// Workouts Home Assistant has, newest first, for the Workouts tab.
    @Published private(set) var recent: [RecordedWorkout] = []

    private let settings = AppSettings.shared
    private let health = HealthStore.shared

    /// Import every workout not handled yet; returns how many were saved.
    @discardableResult
    func importNew() async throws -> Int {
        guard !isImporting else { return 0 }
        isImporting = true
        defer { isImporting = false }
        do {
            let saved = try await run()
            lastMessage = saved == 0
                ? "No new workouts."
                : "Saved \(saved) workout\(saved == 1 ? "" : "s") to Apple Health."
            return saved
        } catch {
            lastMessage = error.localizedDescription
            throw error
        }
    }

    private func run() async throws -> Int {
        let client = try HomeAssistantClient.fromSettings(settings)
        try await health.requestAuthorization()
        // Ask for a little more than needed: a workout that ended before the
        // last import may have been stored after it.
        let since = settings.lastImport?.addingTimeInterval(-24 * 3600)
        let started = Date()
        let treadmills = try await client.treadmills(since: since)
        var saved = 0
        var seen: [RecordedWorkout] = []
        for treadmill in treadmills {
            for session in treadmill.sessions.sorted(by: { $0.start < $1.start }) {
                seen.append(RecordedWorkout(treadmill: treadmill.name, session: session))
                if settings.handledSessionIDs.contains(session.id) { continue }
                // A live workout (iPhone or Watch) already covers this time.
                if try await health.hasOwnWorkout(overlapping: session.start, session.end) {
                    settings.markHandled(session.id)
                    continue
                }
                try await health.saveImported(session, treadmillName: treadmill.name)
                settings.markHandled(session.id)
                saved += 1
            }
        }
        recent = seen.sorted { $0.session.start > $1.session.start }
        settings.markImported(at: started)
        return saved
    }

    /// Ask iOS to run an import in the background, at most every few hours.
    static func scheduleBackgroundImport() {
        let request = BGAppRefreshTaskRequest(identifier: backgroundTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 3 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }
}
