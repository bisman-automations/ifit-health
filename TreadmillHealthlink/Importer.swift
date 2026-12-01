import BackgroundTasks
import Foundation
import WidgetKit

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
    static let backgroundTaskID = "com.bismanautomations.treadmillhealthlink.import"

    @Published private(set) var isImporting = false
    @Published private(set) var lastMessage: String?
    /// "Saving 3 of 12…" while a sync runs.
    @Published private(set) var progress: String?
    /// Workouts Home Assistant has, newest first, for the Workouts tab.
    @Published private(set) var recent: [RecordedWorkout] = []
    /// Home Assistant workouts that are in Apple Health (imported, or covered
    /// by a live workout), as of the last sync.
    @Published private(set) var inHealth: Set<String> = []

    private let settings = AppSettings.shared
    private let health = HealthStore.shared

    struct SyncResult {
        var saved = 0
        var failed = 0
        var total = 0
        var firstError: String?
    }

    /// Save every workout Home Assistant has that isn't in Apple Health yet,
    /// oldest first. Returns how many were saved.
    @discardableResult
    func importNew() async throws -> Int {
        guard !isImporting else { return 0 }
        isImporting = true
        defer {
            isImporting = false
            progress = nil
        }
        do {
            let result = try await sync()
            lastMessage = message(for: result)
            return result.saved
        } catch {
            lastMessage = error.localizedDescription
            throw error
        }
    }

    /// Forget the sample workouts when leaving demo mode.
    func clearDemo() {
        recent = []
        inHealth = []
        lastMessage = nil
    }

    /// This week's totals for the home screen widget.
    private func updateWidget() {
        WeeklySummary.make(starts: recent.map {
            (start: $0.session.start, distanceKm: $0.session.distanceKm, durationS: $0.session.durationS)
        }).save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func message(for result: SyncResult) -> String {
        if settings.isDemo {
            return "Demo mode: these sample workouts aren't saved to Apple Health. Sign in to your Home Assistant in Settings to sync real ones."
        }
        var parts: [String] = []
        if result.saved > 0 {
            parts.append("Saved \(result.saved) workout\(result.saved == 1 ? "" : "s") to Apple Health.")
        }
        if result.failed > 0 {
            parts.append("\(result.failed) couldn't be saved\(result.firstError.map { ": \($0)" } ?? ".")")
        }
        if parts.isEmpty {
            parts.append(result.total == 0
                ? "Home Assistant hasn't recorded any workouts yet."
                : "All \(result.total) workout\(result.total == 1 ? " is" : "s are") in Apple Health.")
        }
        return parts.joined(separator: " ")
    }

    private func sync() async throws -> SyncResult {
        if settings.isDemo {
            // Sample workouts are shown, never saved: Health holds real data only.
            recent = DemoData.workouts()
            inHealth = []
            return SyncResult(total: recent.count)
        }
        let client = try await HomeAssistantClient.fromSettings(settings)
        try await health.requestAuthorization()
        let started = Date()

        // 1. Everything Home Assistant has, without samples (small).
        progress = "Checking Home Assistant…"
        let treadmills = try await client.treadmills(includeSamples: false)
        recent = treadmills
            .flatMap { t in t.sessions.map { RecordedWorkout(treadmill: t.name, session: $0) } }
            .sorted { $0.session.start > $1.session.start }
        updateWidget()

        // 2. What Apple Health already has.
        progress = "Checking Apple Health…"
        var synced = try await health.importedSessionIDs()
        var missing: [RecordedWorkout] = []
        for workout in recent.reversed() where !synced.contains(workout.id) {
            // A live workout (iPhone or Watch) already covers this time.
            if try await health.hasOwnWorkout(overlapping: workout.session.start, workout.session.end) {
                synced.insert(workout.id)
            } else {
                missing.append(workout)
            }
        }
        var result = SyncResult(total: recent.count)
        inHealth = synced
        guard !missing.isEmpty else {
            settings.markImported(at: started)
            return result
        }

        // 3. Samples for the missing ones, then save them oldest first.
        progress = "Downloading \(missing.count) workout\(missing.count == 1 ? "" : "s")…"
        let since = missing.map(\.session.start).min().map { $0.addingTimeInterval(-1) }
        let detailed = try await client.treadmills(since: since, includeSamples: true)
        let byID = Dictionary(
            detailed.flatMap { $0.sessions }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for (index, workout) in missing.enumerated() {
            progress = "Saving \(index + 1) of \(missing.count)…"
            do {
                try await health.saveImported(byID[workout.id] ?? workout.session, treadmillName: workout.treadmill)
                result.saved += 1
                synced.insert(workout.id)
                inHealth = synced
            } catch {
                result.failed += 1
                if result.firstError == nil { result.firstError = error.localizedDescription }
            }
        }
        settings.markImported(at: started)
        return result
    }

    /// Ask iOS to run an import in the background, at most every few hours.
    static func scheduleBackgroundImport() {
        let request = BGAppRefreshTaskRequest(identifier: backgroundTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 3 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }
}
