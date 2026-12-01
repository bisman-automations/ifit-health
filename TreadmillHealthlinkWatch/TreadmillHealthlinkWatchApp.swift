import HealthKit
import SwiftUI
import WatchKit

final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    /// The iPhone started a workout (HKHealthStore.startWatchApp).
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in
            await WorkoutManager.shared.start(configuration: workoutConfiguration)
        }
    }
}

@main
struct TreadmillHealthlinkWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchAppDelegate

    var body: some Scene {
        WindowGroup {
            WorkoutView()
                .environmentObject(WorkoutManager.shared)
                .task {
                    if UserDefaults.standard.bool(forKey: "demoMode") {
                        WorkoutManager.shared.showDemo()
                    } else {
                        await WorkoutManager.shared.requestAuthorization()
                    }
                }
        }
    }
}
