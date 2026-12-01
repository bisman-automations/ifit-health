import ActivityKit
import SwiftUI
import WidgetKit

struct TreadmillLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TreadmillActivityAttributes.self) { context in
            LockScreenView(context: context)
                .padding()
                .activityBackgroundTint(Color.black.opacity(0.6))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading) {
                        Text("Speed").font(.caption2).foregroundStyle(.secondary)
                        Text(formattedSpeed(context.state.speedKph)).font(.headline)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing) {
                        Text("Distance").font(.caption2).foregroundStyle(.secondary)
                        Text(formattedDistance(context.state.distanceKm)).font(.headline)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Label(context.attributes.kind, systemImage: "figure.run.treadmill")
                        Spacer()
                        ElapsedText(context: context)
                            .monospacedDigit()
                    }
                    .font(.subheadline)
                }
            } compactLeading: {
                Image(systemName: "figure.run.treadmill").foregroundStyle(.green)
            } compactTrailing: {
                Text(formattedDistance(context.state.distanceKm, digits: 1))
                    .monospacedDigit()
            } minimal: {
                Image(systemName: "figure.run.treadmill").foregroundStyle(.green)
            }
        }
    }
}

private struct ElapsedText: View {
    let context: ActivityViewContext<TreadmillActivityAttributes>

    var body: some View {
        if context.state.finished {
            Text("Saved")
        } else {
            Text(timerInterval: context.attributes.startDate...Date.distantFuture, countsDown: false)
        }
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<TreadmillActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Treadmill \(context.attributes.kind.lowercased())", systemImage: "figure.run.treadmill")
                    .font(.headline)
                Spacer()
                ElapsedText(context: context)
                    .font(.headline)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
            HStack(alignment: .firstTextBaseline) {
                metric("Distance", formattedDistance(context.state.distanceKm))
                Spacer()
                metric("Speed", formattedSpeed(context.state.speedKph))
                if let incline = context.state.inclinePercent {
                    Spacer()
                    metric("Incline", incline.formatted(.number.precision(.fractionLength(1))) + " %")
                }
                if let heartRate = context.state.heartRate {
                    Spacer()
                    metric("Heart rate", "\(Int(heartRate.rounded())) bpm")
                }
            }
        }
        .foregroundStyle(.white)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.white.opacity(0.7))
            Text(value).font(.title3.bold()).monospacedDigit()
        }
    }
}
