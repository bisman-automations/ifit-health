import Foundation

/// A treadmill as the iFIT Treadmill integration reports it.
struct HATreadmill: Decodable, Identifiable {
    let entryId: String
    let name: String
    let model: String
    let connected: Bool
    let holdConnection: Bool
    let holdConnectionEntityId: String?
    let sessions: [HASession]

    var id: String { entryId }
}

/// A workout recorded by Home Assistant.
struct HASession: Decodable, Identifiable {
    let id: String
    let start: Date
    let end: Date
    let durationS: Double
    let distanceKm: Double
    let avgSpeedKph: Double
    let maxSpeedKph: Double
    let elevationGainM: Double
    /// [seconds since start, speed km/h, incline % or null, distance km]
    let samples: [[Double?]]?
}

enum HomeAssistantError: LocalizedError {
    case notConfigured
    case unauthorized
    case integrationMissing
    case http(Int)
    case unreachable

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Add your Home Assistant address and token in Settings."
        case .unauthorized: "Home Assistant rejected the token. Create a new long-lived access token."
        case .integrationMissing: "The iFIT Treadmill integration isn't set up in Home Assistant (version 0.1.0 or newer)."
        case let .http(code): "Home Assistant answered with HTTP \(code)."
        case .unreachable: "Can't reach Home Assistant."
        }
    }
}

/// Talks to Home Assistant's REST API with a long-lived access token.
struct HomeAssistantClient {
    let baseURL: URL
    let token: String

    @MainActor
    static func fromSettings(_ settings: AppSettings = .shared) throws -> HomeAssistantClient {
        guard settings.isHomeAssistantConfigured,
              let url = URL(string: settings.baseURL.trimmingCharacters(in: .whitespaces))
        else { throw HomeAssistantError.notConfigured }
        return HomeAssistantClient(baseURL: url, token: settings.token)
    }

    /// Treadmills and their recorded workouts (`ifit.get_sessions`).
    func treadmills(since: Date? = nil, includeSamples: Bool = true) async throws -> [HATreadmill] {
        var body: [String: Any] = ["include_samples": includeSamples]
        if let since {
            body["since"] = ISO8601DateFormatter().string(from: since)
        }
        let data = try await post("api/services/ifit/get_sessions?return_response", body: body)
        struct Response: Decodable {
            struct Payload: Decodable { let treadmills: [HATreadmill] }
            let serviceResponse: Payload
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            guard let date = Self.parseDate(text) else {
                throw DecodingError.dataCorrupted(
                    .init(codingPath: decoder.codingPath, debugDescription: "Bad date \(text)")
                )
            }
            return date
        }
        return try decoder.decode(Response.self, from: data).serviceResponse.treadmills
    }

    /// Turn Home Assistant's Hold connection switch on or off.
    func setHoldConnection(entityId: String, on: Bool) async throws {
        _ = try await post(
            "api/services/switch/\(on ? "turn_on" : "turn_off")",
            body: ["entity_id": entityId]
        )
    }

    private func post(_ path: String, body: [String: Any]) async throws -> Data {
        guard let url = URL(string: path, relativeTo: baseURL.appendingPathComponent("")) else {
            throw HomeAssistantError.notConfigured
        }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw HomeAssistantError.unreachable
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200..<300: return data
        case 401, 403: throw HomeAssistantError.unauthorized
        case 400 where path.contains("ifit/"), 404: throw HomeAssistantError.integrationMissing
        default: throw HomeAssistantError.http(status)
        }
    }

    /// Python's isoformat(): "2026-11-30T06:00:00.123456+00:00", with or
    /// without fractional seconds.
    static func parseDate(_ text: String) -> Date? {
        var trimmed = text
        // ISO8601DateFormatter handles at most millisecond precision.
        if let dot = text.firstIndex(of: "."),
           let zone = text[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) {
            let fraction = text[text.index(after: dot)..<zone].prefix(3)
            trimmed = String(text[..<dot]) + "." + fraction + String(text[zone...])
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: trimmed) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: trimmed)
    }
}
