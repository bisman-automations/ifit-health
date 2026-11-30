import IFitKit
import SwiftUI

/// Start, follow and end a live workout.
struct LiveView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var live: LiveWorkoutController

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                switch live.phase {
                case .idle:
                    idle
                case let .preparing(step):
                    ProgressView(step)
                case .running, .ending:
                    running
                case let .finished(message):
                    result(message, systemImage: "checkmark.circle.fill", tint: .green)
                case let .failed(message):
                    result(message, systemImage: "exclamationmark.triangle.fill", tint: .orange)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Treadmill")
        }
    }

    private var idle: some View {
        VStack(spacing: 20) {
            Picker("Workout", selection: $settings.liveKind) {
                ForEach(WorkoutKind.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            Toggle("Use Apple Watch", isOn: $settings.useWatch)

            Text(hint)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button {
                Task { await live.start() }
            } label: {
                Label("Start", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }

    private var hint: String {
        var lines = ["Switch the treadmill on first."]
        if settings.isHomeAssistantConfigured {
            lines.append("Home Assistant lets go of the treadmill during the workout and takes it back after.")
        } else {
            lines.append("Close the iFIT app; only one app can connect to the treadmill.")
        }
        if settings.useWatch {
            lines.append("With your Apple Watch, the workout runs on the watch for heart rate and calories.")
        }
        return lines.joined(separator: " ")
    }

    private var running: some View {
        VStack(spacing: 16) {
            if let start = live.startDate {
                TimelineView(.periodic(from: start, by: 1)) { context in
                    Text(Duration.seconds(context.date.timeIntervalSince(start)).formatted(.time(pattern: .hourMinuteSecond)))
                        .font(.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit())
                }
            }
            Grid(horizontalSpacing: 24, verticalSpacing: 16) {
                GridRow {
                    metric("Speed", Measurement(value: live.speedKph, unit: UnitSpeed.kilometersPerHour)
                        .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1)))))
                    metric("Distance", Measurement(value: live.distanceKm, unit: UnitLength.kilometers)
                        .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(2)))))
                }
                GridRow {
                    metric("Incline", live.inclinePercent.map { "\($0.formatted(.number.precision(.fractionLength(1)))) %" } ?? "–")
                    metric("Climb", Measurement(value: live.elevationGainM, unit: UnitLength.meters)
                        .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0)))))
                }
                GridRow {
                    metric("Heart rate", live.heartRate.map { "\(Int($0)) bpm" } ?? "–")
                    metric("Active", live.activeEnergyKcal.map { "\(Int($0)) kcal" } ?? "–")
                }
            }
            if case let .failed(error) = live.treadmill.status {
                Label(error.localizedDescription, systemImage: "antenna.radiowaves.left.and.right.slash")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            Text(live.onWatch ? "Recording on Apple Watch" : "Recording on iPhone")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button(role: .destructive) {
                Task { await live.end() }
            } label: {
                Label(live.phase == .ending ? "Saving…" : "End", systemImage: "stop.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(live.phase == .ending)
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack {
            Text(value).font(.title2.monospacedDigit())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func result(_ message: String, systemImage: String, tint: Color) -> some View {
        VStack(spacing: 16) {
            Image(systemName: systemImage).font(.system(size: 48)).foregroundStyle(tint)
            Text(message).multilineTextAlignment(.center)
            Button("Done") { live.dismissResult() }
                .buttonStyle(.bordered)
        }
    }
}
