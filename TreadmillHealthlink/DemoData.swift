import Foundation

/// Sample data for demo mode: lets someone without Home Assistant or a
/// treadmill (App Review, screenshots) see every screen. Nothing in demo
/// mode is written to Apple Health: HealthKit must only hold real data.
enum DemoData {
    static let treadmillName = "Treadmill"

    /// Twelve workouts over the last three weeks, newest first.
    static func workouts(now: Date = Date()) -> [RecordedWorkout] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        // (days ago, start hour, minutes, average km/h, climb m)
        let plan: [(Int, Int, Double, Double, Double)] = [
            (0, 6, 32, 6.1, 48), (1, 18, 25, 9.6, 12), (2, 6, 40, 5.8, 75),
            (4, 7, 30, 6.4, 40), (5, 19, 22, 10.1, 8), (7, 6, 45, 5.6, 90),
            (8, 6, 30, 6.2, 36), (10, 18, 28, 9.4, 15), (12, 6, 35, 6.0, 52),
            (14, 7, 50, 5.5, 110), (16, 6, 30, 6.3, 30), (19, 18, 20, 10.4, 6),
        ]
        return plan.compactMap { daysAgo, hour, minutes, speed, climb in
            guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: today),
                  let start = calendar.date(bySettingHour: hour, minute: 5, second: 0, of: day),
                  start < now
            else { return nil }
            let duration = minutes * 60
            let session = HASession(
                id: "demo-\(daysAgo)-\(hour)",
                start: start,
                end: start.addingTimeInterval(duration),
                durationS: duration,
                distanceKm: speed * duration / 3600,
                avgSpeedKph: speed,
                maxSpeedKph: speed + 1.2,
                elevationGainM: climb,
                samples: nil
            )
            return RecordedWorkout(treadmill: treadmillName, session: session)
        }
    }

    /// Speed, incline and heart rate for a demo live workout, `elapsed`
    /// seconds in: a warm-up, a steady walk and a few hill intervals.
    static func live(elapsed: TimeInterval) -> (speedKph: Double, inclinePercent: Double, heartRate: Double) {
        let minutes = elapsed / 60
        let speed = minutes < 1 ? 3.5 + minutes * 2.7 : 6.2
        let incline = minutes.truncatingRemainder(dividingBy: 4) < 2 ? 1.0 : 4.0
        let heartRate = min(142, 92 + minutes * 9 + incline * 2)
        return (speed, incline, heartRate)
    }
}
