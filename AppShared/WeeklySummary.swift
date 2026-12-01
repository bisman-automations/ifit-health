import Foundation

/// This week's treadmill totals, written by the app after every sync and
/// read by the widget. Kept in the shared App Group.
struct WeeklySummary: Codable, Equatable {
    static let appGroup = "group.com.bismanautomations.treadmillhealthlink"
    private static let key = "weeklySummary"

    var weekStart: Date
    var distanceKm: Double
    var workouts: Int
    var durationS: Double
    var updated: Date

    /// The start of the week containing `date`, in the user's calendar.
    static func weekStart(of date: Date, calendar: Calendar = .current) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    /// An empty week, for when nothing has been recorded yet this week.
    static func empty(at date: Date) -> WeeklySummary {
        WeeklySummary(weekStart: weekStart(of: date), distanceKm: 0, workouts: 0, durationS: 0, updated: date)
    }

    /// Totals of the workouts that started this week.
    static func make(starts: [(start: Date, distanceKm: Double, durationS: Double)], now: Date = Date()) -> WeeklySummary {
        let start = weekStart(of: now)
        let thisWeek = starts.filter { $0.start >= start }
        return WeeklySummary(
            weekStart: start,
            distanceKm: thisWeek.reduce(0) { $0 + $1.distanceKm },
            workouts: thisWeek.count,
            durationS: thisWeek.reduce(0) { $0 + $1.durationS },
            updated: now
        )
    }

    /// The stored summary, or an empty one once its week is over.
    static func load(now: Date = Date()) -> WeeklySummary {
        guard let data = UserDefaults(suiteName: appGroup)?.data(forKey: key),
              let summary = try? JSONDecoder().decode(WeeklySummary.self, from: data),
              summary.weekStart == weekStart(of: now)
        else { return .empty(at: now) }
        return summary
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults(suiteName: Self.appGroup)?.set(data, forKey: Self.key)
    }
}
