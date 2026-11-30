import SwiftUI

/// Workouts Home Assistant recorded, and importing them into Apple Health.
struct WorkoutsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var importer: Importer

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        Task { try? await importer.importNew() }
                    } label: {
                        if importer.isImporting {
                            ProgressView()
                        } else {
                            Label("Import from Home Assistant", systemImage: "square.and.arrow.down")
                        }
                    }
                    .disabled(!settings.isHomeAssistantConfigured || importer.isImporting)
                } footer: {
                    footer
                }

                if !importer.recent.isEmpty {
                    Section("Recorded by Home Assistant") {
                        ForEach(importer.recent) { item in
                            row(item.session, treadmill: item.treadmill)
                        }
                    }
                }
            }
            .navigationTitle("Workouts")
            .refreshable { try? await importer.importNew() }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if !settings.isHomeAssistantConfigured {
            Text("Add your Home Assistant in Settings to import workouts recorded without the app.")
        } else if let message = importer.lastMessage {
            Text(message)
        } else if let last = settings.lastImport {
            Text("Last import \(last.formatted(.relative(presentation: .named))).")
        } else {
            Text("Workouts are also imported in the background now and then, and by the Import Treadmill Workouts shortcut.")
        }
    }

    private func row(_ session: HASession, treadmill: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(session.start.formatted(date: .abbreviated, time: .shortened))
                .font(.headline)
            HStack {
                Text(Measurement(value: session.distanceKm, unit: UnitLength.kilometers)
                    .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(2)))))
                Text("·")
                Text(Duration.seconds(session.durationS).formatted(.time(pattern: .hourMinuteSecond)))
                if settings.handledSessionIDs.contains(session.id) {
                    Spacer()
                    Image(systemName: "heart.fill").foregroundStyle(.pink)
                        .accessibilityLabel("In Apple Health")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }
}
