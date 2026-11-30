import Darwin
import Foundation

/// Listens for QZ Companion broadcasts (UDP) on the local network.
///
/// Uses a plain BSD socket with address reuse, so other apps can listen on
/// the same port. On iOS, receiving broadcasts needs the
/// `com.apple.developer.networking.multicast` entitlement (which Apple grants
/// on request) and the user's Local Network permission.
public final class ConsoleListener: @unchecked Sendable {
    public typealias Handler = @Sendable (_ host: String, _ readings: [Reading]) -> Void

    public enum ListenerError: Error, Equatable {
        case socket(Int32)
    }

    private let port: UInt16
    private let handler: Handler
    private let queue = DispatchQueue(label: "IFitKit.ConsoleListener")
    private var socketFD: Int32 = -1
    private var source: DispatchSourceRead?

    public init(port: UInt16 = ConsoleParser.port, handler: @escaping Handler) {
        self.port = port
        self.handler = handler
    }

    deinit { stop() }

    public var isListening: Bool { source != nil }

    /// The bound port (useful when created with port 0).
    public var boundPort: UInt16? {
        guard socketFD >= 0 else { return nil }
        var address = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let fd = socketFD
        let result = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        return result == 0 ? UInt16(bigEndian: address.sin_port) : nil
    }

    /// Open the socket and start delivering readings to the handler.
    public func start() throws {
        guard source == nil else { return }
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { throw ListenerError.socket(errno) }
        var yes: Int32 = 1
        let size = socklen_t(MemoryLayout<Int32>.size)
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, size)
        setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &yes, size)
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, size)

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr = in_addr(s_addr: INADDR_ANY)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            let error = errno
            close(fd)
            throw ListenerError.socket(error)
        }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        socketFD = fd

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.receive(fd) }
        source.setCancelHandler { close(fd) }
        self.source = source
        source.resume()
    }

    /// Close the socket.
    public func stop() {
        source?.cancel()
        source = nil
        socketFD = -1
    }

    private func receive(_ fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: 2048)
        while true {
            var sender = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = buffer.withUnsafeMutableBytes { bytes in
                withUnsafeMutablePointer(to: &sender) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        recvfrom(fd, bytes.baseAddress, bytes.count, 0, $0, &length)
                    }
                }
            }
            guard count > 0 else { return }
            let readings = ConsoleParser.parse(datagram: Data(buffer[0..<count]))
            guard !readings.isEmpty else { continue }
            var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            var addr = sender.sin_addr
            inet_ntop(AF_INET, &addr, &text, socklen_t(INET_ADDRSTRLEN))
            handler(String(cString: text), readings)
        }
    }
}
