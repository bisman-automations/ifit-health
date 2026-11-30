import SwiftUI

@main
struct IFitHealthApp: App {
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
            if phase == .background {
                Importer.scheduleBackgroundImport()
            }
        }
        .backgroundTask(.appRefresh(Importer.backgroundTaskID)) {
            await Importer.scheduleBackgroundImport()
            _ = try? await Importer.shared.importNew()
        }
    }
}
