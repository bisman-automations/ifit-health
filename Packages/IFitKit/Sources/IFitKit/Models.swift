import Foundation

/// One write to the iFIT command characteristic.
public struct Frame: Sendable, Equatable {
    public let data: Data
    /// Wait (briefly) for a notification after writing this frame.
    public let waitForResponse: Bool

    public init(data: Data, waitForResponse: Bool = false) {
        self.data = data
        self.waitForResponse = waitForResponse
    }

    public init(hex: String, waitForResponse: Bool = false) {
        self.init(data: Data(hexString: hex), waitForResponse: waitForResponse)
    }
}

/// Handshake and keep-alive frames for one treadmill model.
public struct TreadmillProfile: Sendable, Identifiable, Hashable {
    /// Same key as ifit-ble in Python and the Home Assistant integration.
    public let key: String
    public let name: String
    public let initFrames: [Frame]
    public let poll: [[Frame]]

    public var id: String { key }

    public init(key: String, name: String, initFrames: [Frame], poll: [[Frame]]) {
        self.key = key
        self.name = name
        self.initFrames = initFrames
        self.poll = poll
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.key == rhs.key }
    public func hash(into hasher: inout Hasher) { hasher.combine(key) }

    private static let byKey: [String: TreadmillProfile] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.key, $0) }
    )

    /// The profile for a model key, e.g. the `model` Home Assistant reports.
    public static func named(_ key: String) -> TreadmillProfile? { byKey[key] }

    /// The fallback for models that are not listed.
    public static var fallback: TreadmillProfile { byKey["default"]! }
}

/// Latest telemetry from the treadmill.
public struct TreadmillState: Sendable, Equatable {
    public let speedKph: Double
    /// Nil on models that don't report incline.
    public let inclinePercent: Double?

    public init(speedKph: Double, inclinePercent: Double?) {
        self.speedKph = speedKph
        self.inclinePercent = inclinePercent
    }
}

extension Data {
    /// Bytes from a hex string such as "fe020802". Invalid pairs are skipped.
    public init(hexString: String) {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(hexString.count / 2)
        var index = hexString.startIndex
        while index < hexString.endIndex {
            let next = hexString.index(index, offsetBy: 2, limitedBy: hexString.endIndex) ?? hexString.endIndex
            if let byte = UInt8(hexString[index..<next], radix: 16) {
                bytes.append(byte)
            }
            index = next
        }
        self.init(bytes)
    }
}
