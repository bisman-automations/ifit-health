import SwiftUI
import WidgetKit

struct WeeklyEntry: TimelineEntry {
    let date: Date
    let summary: WeeklySummary
}

struct WeeklyProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeeklyEntry {
        WeeklyEntry(date: Date(), summary: WeeklySummary(
            weekStart: WeeklySummary.weekStart(of: Date()), distanceKm: 12.4, workouts: 4, durationS: 9000, updated: Date()
        ))
    }

    func getSnapshot(in context: Context, completion: @escaping (WeeklyEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : WeeklyEntry(date: Date(), summary: .load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeeklyEntry>) -> Void) {
        let now = Date()
        // The app reloads the widget after each sync; otherwise start again
        // with the new week.
        let nextWeek = Calendar.current.date(byAdding: .weekOfYear, value: 1, to: WeeklySummary.weekStart(of: now))
            ?? now.addingTimeInterval(86400)
        completion(Timeline(entries: [WeeklyEntry(date: now, summary: .load(now: now))], policy: .after(nextWeek)))
    }
}

struct WeeklyDistanceView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WeeklyEntry

    var body: some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Label("Treadmill", systemImage: "figure.run.treadmill")
                    .font(.headline)
                Text(formattedDistance(entry.summary.distanceKm, digits: 1))
                Text("this week").foregroundStyle(.secondary)
            }
        case .accessoryInline:
            Label("\(formattedDistance(entry.summary.distanceKm, digits: 1)) this week", systemImage: "figure.run.treadmill")
        default:
            VStack(alignment: .leading, spacing: 4) {
                Label("This week", systemImage: "figure.run.treadmill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(formattedDistance(entry.summary.distanceKm, digits: 1))
                    .font(.title2.bold())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(entry.summary.workouts == 1 ? "1 workout" : "\(entry.summary.workouts) workouts")
                    .font(.caption)
                Text(Duration.seconds(entry.summary.durationS).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct WeeklyDistanceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WeeklyDistance", provider: WeeklyProvider()) { entry in
            WeeklyDistanceView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Treadmill this week")
        .description("Distance, workouts and time on the treadmill this week, from Home Assistant.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryInline])
    }
}
