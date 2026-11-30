import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        TabView {
            LiveView()
                .tabItem { Label("Live", systemImage: "figure.run.treadmill") }
            WorkoutsView()
                .tabItem { Label("Workouts", systemImage: "list.bullet") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gear") }
        }
    }
}
