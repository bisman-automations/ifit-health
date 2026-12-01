import Foundation

/// "Sign in with Home Assistant": Home Assistant's own login (OAuth 2 /
/// IndieAuth), the way the Home Assistant Companion app signs in.
///
/// The client ID is a public web page (docs/index.html, served by GitHub
/// Pages) that names `treadlink://auth-callback` as an allowed redirect, so
/// Home Assistant sends the login back to this app. The password only ever
/// goes to the user's own Home Assistant.
enum HomeAssistantAuth {
    static let clientID = "https://bisman-automations.github.io/treadmill-healthlink/"
    static let callbackScheme = "treadlink"
    static let redirectURI = "treadlink://auth-callback"

    struct Tokens: Decodable {
        let accessToken: String
        let expiresIn: Double
        /// Only in the first exchange; refreshing keeps the same one.
        let refreshToken: String?
    }

    enum AuthError: LocalizedError {
        case badAddress
        case cancelled
        case denied(String)
        case signedOut
        case http(Int)

        var errorDescription: String? {
            switch self {
            case .badAddress: "Enter your Home Assistant address first."
            case .cancelled: "Sign-in was cancelled."
            case let .denied(reason): "Home Assistant didn't sign you in: \(reason)."
            case .signedOut: "Home Assistant signed this app out. Sign in again in Settings."
            case let .http(code): "Home Assistant answered with HTTP \(code) while signing in."
            }
        }
    }

    /// The page in Home Assistant where the user signs in.
    static func authorizeURL(base: URL, state: String) -> URL? {
        var components = URLComponents(
            url: base.appendingPathComponent("auth/authorize"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "state", value: state),
        ]
        return components?.url
    }

    /// The one-time code Home Assistant sent back, after checking `state`.
    static func code(from callback: URL, state: String) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let error = value("error") {
            throw AuthError.denied(value("error_description") ?? error)
        }
        guard value("state") == state, let code = value("code"), !code.isEmpty else {
            throw AuthError.denied("the reply didn't match this sign-in")
        }
        return code
    }

    /// Swap the one-time code for an access token and a refresh token.
    static func exchange(code: String, base: URL) async throws -> Tokens {
        try await token(base: base, form: [
            "grant_type": "authorization_code",
            "code": code,
            "client_id": clientID,
        ])
    }

    /// A new access token (they last 30 minutes).
    static func refresh(_ refreshToken: String, base: URL) async throws -> Tokens {
        try await token(base: base, form: [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": clientID,
        ])
    }

    /// Ends this app's login in Home Assistant (best effort).
    static func revoke(_ refreshToken: String, base: URL) async {
        _ = try? await post(base: base, form: ["token": refreshToken, "action": "revoke"])
    }

    private static func token(base: URL, form: [String: String]) async throws -> Tokens {
        let (status, data) = try await post(base: base, form: form)
        switch status {
        case 200:
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            return try decoder.decode(Tokens.self, from: data)
        case 400, 401, 403:
            // invalid_grant: the login was removed in Home Assistant.
            throw AuthError.signedOut
        default:
            throw AuthError.http(status)
        }
    }

    private static func post(base: URL, form: [String: String]) async throws -> (Int, Data) {
        var request = URLRequest(url: base.appendingPathComponent("auth/token"), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        request.httpBody = form
            .map { key, value in
                "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
            }
            .joined(separator: "&")
            .data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    /// Tidies a typed address: adds http:// when there is no scheme, the
    /// default port when there is neither scheme nor port, and drops any
    /// path or trailing slash. Nil if it can't be an address.
    static func normalize(_ input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        let hadScheme = text.contains("://")
        if !hadScheme { text = "http://" + text }
        guard var components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty
        else { return nil }
        components.scheme = scheme
        if !hadScheme, components.port == nil { components.port = 8123 }
        components.path = ""
        components.query = nil
        components.fragment = nil
        return components.url
    }
}
