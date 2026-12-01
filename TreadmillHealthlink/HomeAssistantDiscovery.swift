import Foundation
import Network

/// Finds Home Assistant on the local network: it advertises
/// `_home-assistant._tcp` with its name and address.
@MainActor
final class HomeAssistantDiscovery: ObservableObject {
    struct Server: Identifiable, Hashable {
        let id: String
        let name: String
        let url: String
    }

    @Published private(set) var servers: [Server] = []
    @Published private(set) var isSearching = false
    private var browser: NWBrowser?

    func start() {
        guard browser == nil else { return }
        let browser = NWBrowser(
            for: .bonjourWithTXTRecord(type: "_home-assistant._tcp", domain: nil),
            using: .tcp
        )
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let found = Array(Set(results.compactMap(Self.server(from:))))
                .sorted { $0.name < $1.name }
            Task { @MainActor in self?.servers = found }
        }
        browser.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                switch state {
                case .ready: self?.isSearching = true
                case .failed, .cancelled: self?.isSearching = false
                default: break
                }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
        isSearching = false
    }

    nonisolated private static func server(from result: NWBrowser.Result) -> Server? {
        guard case let .bonjour(txt) = result.metadata else { return nil }
        func value(_ key: String) -> String? {
            guard let text = txt[key]?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
            return text
        }
        guard let address = value("internal_url") ?? value("base_url"),
              let url = HomeAssistantAuth.normalize(address)
        else { return nil }
        var serviceName: String?
        if case let .service(name, _, _, _) = result.endpoint { serviceName = name }
        let name = value("location_name") ?? serviceName ?? "Home Assistant"
        return Server(id: value("uuid") ?? url.absoluteString, name: name, url: url.absoluteString)
    }
}
