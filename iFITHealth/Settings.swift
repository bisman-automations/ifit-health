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

    /// Long-lived access token, kept in the Keychain.
    @Published var token: String {
        didSet { Keychain.set(token, for: "haToken") }
    }

    /// Treadmill model for live workouts. Nil uses the model set in Home
    /// Assistant, or "Other / not listed" without Home Assistant.
    @Published var modelOverride: String? {
        didSet { defaults.set(modelOverride, forKey: "modelOverride") }
    }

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

    /// Home Assistant session ids already handled (saved, or skipped because
    /// a live workout covers them).
    private(set) var handledSessionIDs: Set<String> {
        didSet { defaults.set(Array(handledSessionIDs), forKey: "handledSessionIDs") }
    }

    private init() {
        baseURL = defaults.string(forKey: "baseURL") ?? ""
        token = Keychain.get("haToken") ?? ""
        modelOverride = defaults.string(forKey: "modelOverride")
        liveKind = WorkoutKind(rawValue: defaults.string(forKey: "liveKind") ?? "") ?? .walk
        useWatch = defaults.object(forKey: "useWatch") as? Bool ?? true
        lastImport = defaults.object(forKey: "lastImport") as? Date
        handledSessionIDs = Set(defaults.stringArray(forKey: "handledSessionIDs") ?? [])
    }

    var isHomeAssistantConfigured: Bool {
        URL(string: baseURL)?.host != nil && !token.isEmpty
    }

    func markHandled(_ id: String) {
        handledSessionIDs.insert(id)
    }

    func markImported(at date: Date) {
        lastImport = date
    }
}

/// Minimal Keychain storage for one string per key.
enum Keychain {
    private static let service = Bundle.main.bundleIdentifier ?? "com.bismanautomations.ifithealth"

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
