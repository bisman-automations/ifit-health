import IFitKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var testResult: String?
    @State private var testing = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("http://homeassistant.local:8123", text: $settings.baseURL)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Long-lived access token", text: $settings.token)
                    Button {
                        Task { await test() }
                    } label: {
                        if testing { ProgressView() } else { Text("Test connection") }
                    }
                    .disabled(!settings.isHomeAssistantConfigured || testing)
                } header: {
                    Text("Home Assistant")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if let testResult { Text(testResult) }
                        Text("Needs the iFIT Treadmill integration. Create a token on your Home Assistant profile page, under Security.")
                    }
                }

                Section {
                    Picker("Model", selection: $settings.modelOverride) {
                        Text("From Home Assistant").tag(String?.none)
                        ForEach(TreadmillProfile.all) { profile in
                            Text(profile.name).tag(Optional(profile.key))
                        }
                    }
                } header: {
                    Text("Treadmill")
                } footer: {
                    Text("Used for live workouts. Leave it on From Home Assistant to use the model set in the integration.")
                }

                Section("Apple Health") {
                    Button("Allow access to Health") {
                        Task { try? await HealthStore.shared.requestAuthorization() }
                    }
                }
            }
            .navigationTitle("Settings")
        }
    }

    private func test() async {
        testing = true
        defer { testing = false }
        do {
            let client = try HomeAssistantClient.fromSettings(settings)
            let treadmills = try await client.treadmills(includeSamples: false)
            testResult = treadmills.isEmpty
                ? "Connected, but no iFIT treadmill is set up in Home Assistant."
                : "Connected: " + treadmills.map(\.name).joined(separator: ", ") + "."
        } catch {
            testResult = error.localizedDescription
        }
    }
}
