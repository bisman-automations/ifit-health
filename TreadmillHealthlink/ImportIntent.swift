import AppIntents

/// "Import Treadmill Workouts": for a Shortcuts automation (for example when
/// you leave the gym, or every evening).
struct ImportWorkoutsIntent: AppIntent {
    static let title: LocalizedStringResource = "Import Treadmill Workouts"
    static let description = IntentDescription(
        "Saves workouts that Home Assistant recorded on your treadmill to the Health app."
    )

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let saved = try await Importer.shared.importNew()
        let text = saved == 0
            ? "No new treadmill workouts."
            : "Saved \(saved) treadmill workout\(saved == 1 ? "" : "s") to Apple Health."
        return .result(dialog: "\(text)")
    }
}

struct TreadmillHealthlinkShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ImportWorkoutsIntent(),
            phrases: ["Import treadmill workouts in \(.applicationName)"],
            shortTitle: "Import Workouts",
            systemImageName: "figure.run.treadmill"
        )
    }
}
