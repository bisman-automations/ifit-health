import Foundation
import Security

/// What the user set up: their Home Assistant, and how workouts are saved.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults = UserDefaults.standard

    /// Home Assistant base URL, e.g. http://homeassistant.local:8123
    @Published var baseURL: String {
        didSet { defaults.set(baseURL, forKey: "baseURL") }
    }

    /// Long-lived access token, kept in the Keychain. Only used when the
    /// app isn't signed in with Home Assistant's login.
    @Published var token: String {
        didSet { Keychain.set(token, for: "haToken") }
    }

    /// Demo mode: sample treadmill and workouts, nothing saved to Health.
    /// Also set by launching with `-demoMode YES` (screenshots).
    @Published var isDemo: Bool {
        didSet { defaults.set(isDemo, forKey: "demoMode") }
    }

    /// Signed in with Home Assistant's login ("Sign in with Home Assistant").
    @Published private(set) var isSignedIn: Bool
    private var accessToken: String?
    private var accessExpiry: Date?
    private var refreshing: Task<HomeAssistantAuth.Tokens, Error>?

    /// Walk or run for live workouts.
    @Published var liveKind: WorkoutKind {
        didSet { defaults.set(liveKind.rawValue, forKey: "liveKind") }
    }

    /// Run live workouts on the Apple Watch (heart rate, calories) when one
    /// is paired.
    @Published var useWatch: Bool {
        didSet { defaults.set(useWatch, forKey: "useWatch") }
    }

    /// When workouts were last imported from Home Assistant.
    @Published private(set) var lastImport: Date? {
        didSet { defaults.set(lastImport, forKey: "lastImport") }
    }


    private init() {
        baseURL = defaults.string(forKey: "baseURL") ?? ""
        token = Keychain.get("haToken") ?? ""
        isSignedIn = Keychain.get("haRefreshToken") != nil
        isDemo = defaults.bool(forKey: "demoMode")
        liveKind = WorkoutKind(rawValue: defaults.string(forKey: "liveKind") ?? "") ?? .walk
        useWatch = defaults.object(forKey: "useWatch") as? Bool ?? true
        lastImport = defaults.object(forKey: "lastImport") as? Date
        // No longer used: Apple Health itself says what has been synced.
        defaults.removeObject(forKey: "handledSessionIDs")
    }

    var isHomeAssistantConfigured: Bool {
        isDemo || (homeAssistantURL != nil && (isSignedIn || !token.isEmpty))
    }

    var homeAssistantURL: URL? {
        HomeAssistantAuth.normalize(baseURL)
    }

    /// Keep a new sign-in: the address it was made with and its tokens.
    func signedIn(to url: URL, with tokens: HomeAssistantAuth.Tokens) {
        baseURL = url.absoluteString
        if let refresh = tokens.refreshToken { Keychain.set(refresh, for: "haRefreshToken") }
        accessToken = tokens.accessToken
        accessExpiry = Date().addingTimeInterval(tokens.expiresIn)
        token = ""
        isSignedIn = true
    }

    /// Forget the sign-in, and end it in Home Assistant too.
    func signOut() async {
        let refresh = Keychain.get("haRefreshToken")
        Keychain.set("", for: "haRefreshToken")
        accessToken = nil
        accessExpiry = nil
        isSignedIn = false
        if let refresh, let url = homeAssistantURL {
            await HomeAssistantAuth.revoke(refresh, base: url)
        }
    }

    /// A token for the next request: the long-lived token, or a fresh
    /// access token from the sign-in (renewed a minute before it expires).
    func currentToken() async throws -> String {
        guard isSignedIn else { return token }
        if let accessToken, let accessExpiry, accessExpiry.timeIntervalSinceNow > 60 {
            return accessToken
        }
        if let refreshing { return try await refreshing.value.accessToken }
        guard let refresh = Keychain.get("haRefreshToken"), let url = homeAssistantURL else {
            isSignedIn = false
            throw HomeAssistantAuth.AuthError.signedOut
        }
        // One renewal at a time; requests that need it meanwhile wait for it.
        let task = Task { try await HomeAssistantAuth.refresh(refresh, base: url) }
        refreshing = task
        defer { refreshing = nil }
        do {
            let tokens = try await task.value
            accessToken = tokens.accessToken
            accessExpiry = Date().addingTimeInterval(tokens.expiresIn)
            return tokens.accessToken
        } catch HomeAssistantAuth.AuthError.signedOut {
            Keychain.set("", for: "haRefreshToken")
            isSignedIn = false
            throw HomeAssistantAuth.AuthError.signedOut
        }
    }

    func markImported(at date: Date) {
        lastImport = date
    }
}

/// Minimal Keychain storage for one string per key.
enum Keychain {
    private static let service = Bundle.main.bundleIdentifier ?? "com.bismanautomations.treadmillhealthlink"

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String, for key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty else { return }
        var attributes = query
        attributes[kSecValueData as String] = Data(value.utf8)
        // Available to background imports once the phone has been unlocked.
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }
}
