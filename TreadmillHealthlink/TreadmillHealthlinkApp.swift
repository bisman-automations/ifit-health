import SwiftUI

@main
struct TreadmillHealthlinkApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Must be in place before the watch mirrors a workout to the phone.
        LiveWorkoutController.shared.installMirroringHandler()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(AppSettings.shared)
                .environmentObject(Importer.shared)
                .environmentObject(LiveWorkoutController.shared)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                Importer.scheduleBackgroundImport()
            case .active where AppSettings.shared.isHomeAssistantConfigured:
                // Catch up every time the app is opened.
                Task { try? await Importer.shared.importNew() }
            default:
                break
            }
        }
        .backgroundTask(.appRefresh(Importer.backgroundTaskID)) {
            await Importer.scheduleBackgroundImport()
            _ = try? await Importer.shared.importNew()
        }
    }
}
