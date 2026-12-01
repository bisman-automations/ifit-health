import AuthenticationServices
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @StateObject private var discovery = HomeAssistantDiscovery()
    @State private var message: String?
    @State private var working = false
    @State private var showTokenEntry = false

    var body: some View {
        NavigationStack {
            Form {
                if settings.isDemo {
                    demoSection
                } else if settings.isSignedIn {
                    signedInSection
                } else {
                    signInSection
                }

                Section("Apple Health") {
                    Button("Allow access to Health") {
                        Task { try? await HealthStore.shared.requestAuthorization() }
                    }
                }
            }
            .navigationTitle("Settings")
            .onAppear { if !settings.isSignedIn && !settings.isDemo { discovery.start() } }
            .onDisappear { discovery.stop() }
        }
    }

    // MARK: - Demo

    private var demoSection: some View {
        Section {
            LabeledContent("Home Assistant", value: "Demo")
            Button("Leave demo mode") {
                settings.isDemo = false
                Importer.shared.clearDemo()
                discovery.start()
            }
        } header: {
            Text("Home Assistant")
        } footer: {
            Text("Demo mode shows a sample treadmill and workouts, and a simulated live workout. Nothing is saved to Apple Health.")
        }
    }

    // MARK: - Signed in

    private var signedInSection: some View {
        Section {
            LabeledContent("Home Assistant", value: settings.homeAssistantURL?.host() ?? settings.baseURL)
            Button {
                Task { await test() }
            } label: {
                if working { ProgressView() } else { Text("Test connection") }
            }
            .disabled(working)
            Button("Sign out", role: .destructive) {
                Task {
                    await settings.signOut()
                    message = nil
                    discovery.start()
                }
            }
        } header: {
            Text("Home Assistant")
        } footer: {
            if let message { Text(message) }
        }
    }

    // MARK: - Not signed in

    private var signInSection: some View {
        Group {
            Section {
                ForEach(discovery.servers) { server in
                    Button {
                        settings.baseURL = server.url
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(server.name)
                                Text(server.url).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if settings.homeAssistantURL?.absoluteString == server.url {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                }
                if discovery.servers.isEmpty {
                    HStack {
                        ProgressView()
                        Text("Looking for Home Assistant on this network…")
                            .foregroundStyle(.secondary)
                    }
                }
                TextField("Or its address, e.g. http://homeassistant.local:8123", text: $settings.baseURL)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button {
                    Task { await signIn() }
                } label: {
                    if working { ProgressView() } else { Text("Sign in with Home Assistant") }
                }
                .disabled(settings.homeAssistantURL == nil || working)
            } header: {
                Text("Home Assistant")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if let message { Text(message) }
                    Text("Needs the Treadmill Mgmt integration. You sign in on your own Home Assistant's login page; your password never goes to this app.")
                }
            }

            Section {
                Button("Try the demo") {
                    settings.isDemo = true
                    discovery.stop()
                    message = nil
                    Task { try? await Importer.shared.importNew() }
                }
            } footer: {
                Text("No Home Assistant yet? See the app with a sample treadmill and workouts. Nothing is saved to Apple Health.")
            }

            Section {
                DisclosureGroup("Use an access token instead", isExpanded: $showTokenEntry) {
                    SecureField("Long-lived access token", text: $settings.token)
                    Button {
                        Task { await test() }
                    } label: {
                        if working { ProgressView() } else { Text("Test connection") }
                    }
                    .disabled(!settings.isHomeAssistantConfigured || working)
                }
            } footer: {
                if showTokenEntry {
                    Text("Create one on your Home Assistant profile page, under Security.")
                }
            }
        }
    }

    // MARK: - Actions

    private func signIn() async {
        guard let base = settings.homeAssistantURL else {
            message = HomeAssistantAuth.AuthError.badAddress.localizedDescription
            return
        }
        working = true
        defer { working = false }
        let state = UUID().uuidString
        do {
            guard let url = HomeAssistantAuth.authorizeURL(base: base, state: state) else {
                throw HomeAssistantAuth.AuthError.badAddress
            }
            let callback = try await webAuthenticationSession.authenticate(
                using: url,
                callbackURLScheme: HomeAssistantAuth.callbackScheme,
                preferredBrowserSession: .ephemeral
            )
            let code = try HomeAssistantAuth.code(from: callback, state: state)
            let tokens = try await HomeAssistantAuth.exchange(code: code, base: base)
            settings.signedIn(to: base, with: tokens)
            discovery.stop()
            await test()
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }

    private func test() async {
        working = true
        defer { working = false }
        do {
            let client = try await HomeAssistantClient.fromSettings(settings)
            let treadmills = try await client.treadmills(includeSamples: false)
            message = treadmills.isEmpty
                ? "Connected, but no treadmill is set up in Home Assistant."
                : "Connected: " + treadmills.map(\.name).joined(separator: ", ") + "."
        } catch {
            message = error.localizedDescription
        }
    }
}
