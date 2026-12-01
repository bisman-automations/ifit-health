import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var settings: AppSettings
    // Launch arguments for the App Store screenshots:
    // -initialTab live|workouts|settings, -demoStartLive YES (demo mode only).
    @State private var tab = UserDefaults.standard.string(forKey: "initialTab") ?? "live"

    var body: some View {
        TabView(selection: $tab) {
            LiveView()
                .tabItem { Label("Live", systemImage: "figure.run.treadmill") }
                .tag("live")
            WorkoutsView()
                .tabItem { Label("Workouts", systemImage: "list.bullet") }
                .tag("workouts")
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gear") }
                .tag("settings")
        }
        .task {
            if settings.isDemo, UserDefaults.standard.bool(forKey: "demoStartLive") {
                await LiveWorkoutController.shared.start()
            }
        }
    }
}
