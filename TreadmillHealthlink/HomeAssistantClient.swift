import Foundation

/// A treadmill as the Treadmill Mgmt integration reports it.
struct HATreadmill: Decodable, Identifiable {
    /// The integration's entities, for live workouts.
    struct Entities: Decodable {
        let speed: String?
        let incline: String?
        let heartRate: String?
        let distance: String?
        let receiving: String?
    }

    let entryId: String
    let name: String
    let receiving: Bool
    let entities: Entities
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
        case .integrationMissing: "The Treadmill Mgmt integration isn't set up in Home Assistant (version 3.0.0 or newer)."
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
    static func fromSettings(_ settings: AppSettings? = nil) throws -> HomeAssistantClient {
        let settings = settings ?? AppSettings.shared
        guard settings.isHomeAssistantConfigured,
              let url = URL(string: settings.baseURL.trimmingCharacters(in: .whitespaces))
        else { throw HomeAssistantError.notConfigured }
        return HomeAssistantClient(baseURL: url, token: settings.token)
    }

    /// Treadmills and their recorded workouts (`treadmill_mgmt.get_sessions`).
    func treadmills(since: Date? = nil, includeSamples: Bool = true) async throws -> [HATreadmill] {
        var body: [String: Any] = ["include_samples": includeSamples]
        if let since {
            body["since"] = ISO8601DateFormatter().string(from: since)
        }
        let data = try await post("api/services/treadmill_mgmt/get_sessions?return_response", body: body)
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

    /// Follow entity states over Home Assistant's WebSocket API
    /// (`subscribe_entities`). Yields (entity ID, state) on every change.
    /// A new state for one entity, with its unit of measurement when
    /// Home Assistant sent it (the first time, and whenever it changes).
    struct StateUpdate: Sendable {
        let entityId: String
        let state: String
        let unit: String?
    }

    func states(of entityIds: [String]) -> AsyncThrowingStream<StateUpdate, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await streamStates(entityIds, into: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func streamStates(
        _ entityIds: [String],
        into continuation: AsyncThrowingStream<StateUpdate, Error>.Continuation
    ) async throws {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw HomeAssistantError.notConfigured
        }
        components.scheme = components.scheme == "https" ? "wss" : "ws"
        components.path = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).isEmpty
            ? "/api/websocket"
            : "/" + components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/api/websocket"
        guard let url = components.url else { throw HomeAssistantError.notConfigured }

        let socket = URLSession.shared.webSocketTask(with: url)
        socket.resume()
        defer { socket.cancel(with: .goingAway, reason: nil) }

        func receive() async throws -> [String: Any] {
            let message: URLSessionWebSocketTask.Message
            do {
                message = try await socket.receive()
            } catch {
                throw HomeAssistantError.unreachable
            }
            let data: Data = switch message {
            case let .string(text): Data(text.utf8)
            case let .data(data): data
            @unknown default: Data()
            }
            return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        }
        func send(_ object: [String: Any]) async throws {
            let data = try JSONSerialization.data(withJSONObject: object)
            try await socket.send(.string(String(decoding: data, as: UTF8.self)))
        }

        _ = try await receive() // auth_required
        try await send(["type": "auth", "access_token": token])
        guard (try await receive())["type"] as? String == "auth_ok" else {
            throw HomeAssistantError.unauthorized
        }
        try await send(["id": 1, "type": "subscribe_entities", "entity_ids": entityIds])

        while !Task.isCancelled {
            let message = try await receive()
            guard message["type"] as? String == "event",
                  let event = message["event"] as? [String: Any]
            else { continue }
            // "a": full states added; "c": changes ("+" holds new values).
            // In both, "s" is the state and "a" the (changed) attributes.
            func yield(_ entityId: String, _ compressed: [String: Any]?) {
                guard let compressed, let state = compressed["s"] as? String else { return }
                let unit = (compressed["a"] as? [String: Any])?["unit_of_measurement"] as? String
                continuation.yield(StateUpdate(entityId: entityId, state: state, unit: unit))
            }
            for (entityId, value) in event["a"] as? [String: Any] ?? [:] {
                yield(entityId, value as? [String: Any])
            }
            for (entityId, value) in event["c"] as? [String: Any] ?? [:] {
                yield(entityId, (value as? [String: Any])?["+"] as? [String: Any])
            }
        }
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
        case 400 where path.contains("treadmill_mgmt/"), 404: throw HomeAssistantError.integrationMissing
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
