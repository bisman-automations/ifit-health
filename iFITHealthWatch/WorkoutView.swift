import SwiftUI

struct WorkoutView: View {
    @EnvironmentObject private var workout: WorkoutManager

    var body: some View {
        if workout.isRunning {
            running
        } else {
            idle
        }
    }

    private var idle: some View {
        VStack(spacing: 8) {
            Image(systemName: "figure.run.treadmill")
                .font(.largeTitle)
                .foregroundStyle(.green)
            Text("Start a workout in iFIT Health on your iPhone.")
                .font(.footnote)
                .multilineTextAlignment(.center)
            if let saved = workout.lastSaved {
                Text("Last saved \(saved.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var running: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                if let start = workout.startDate {
                    TimelineView(.periodic(from: start, by: 1)) { context in
                        Text(Duration.seconds(context.date.timeIntervalSince(start)).formatted(.time(pattern: .hourMinuteSecond)))
                            .font(.title2.monospacedDigit())
                            .foregroundStyle(.yellow)
                    }
                }
                Text(Measurement(value: workout.distanceKm, unit: UnitLength.kilometers)
                    .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(2)))))
                Text(Measurement(value: workout.speedKph, unit: UnitSpeed.kilometersPerHour)
                    .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1)))))
                Text(workout.heartRate.map { "\(Int($0)) bpm" } ?? "– bpm")
                    .foregroundStyle(.red)
                Text(workout.activeEnergyKcal.map { "\(Int($0)) kcal" } ?? "– kcal")
                Button(role: .destructive) {
                    workout.end()
                } label: {
                    Label("End", systemImage: "stop.fill")
                }
                .padding(.top, 8)
            }
            .font(.title3.monospacedDigit())
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
