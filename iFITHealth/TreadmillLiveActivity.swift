import ActivityKit
import Foundation
import WidgetKit

/// Starts, updates and ends the live workout's Live Activity.
@MainActor
final class TreadmillLiveActivity {
    private var activity: Activity<TreadmillActivityAttributes>?
    private var lastUpdate = Date.distantPast

    func start(kind: String, startDate: Date, state: TreadmillActivityAttributes.ContentState) {
        guard activity == nil, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(
            attributes: TreadmillActivityAttributes(kind: kind, startDate: startDate),
            content: ActivityContent(state: state, staleDate: nil)
        )
        lastUpdate = Date()
    }

    /// At most every 5 seconds; the elapsed time counts on its own.
    func update(_ state: TreadmillActivityAttributes.ContentState) {
        guard let activity else { return }
        let now = Date()
        guard now.timeIntervalSince(lastUpdate) >= 5 else { return }
        lastUpdate = now
        Task {
            await activity.update(ActivityContent(state: state, staleDate: now.addingTimeInterval(60)))
        }
    }

    func end(_ state: TreadmillActivityAttributes.ContentState?) {
        guard let activity else { return }
        self.activity = nil
        Task {
            let content = state.map { ActivityContent(state: $0, staleDate: nil) }
            await activity.end(content, dismissalPolicy: .default)
        }
    }
}
