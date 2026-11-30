import Foundation

/// What a broadcast line reports. Raw values match ifit-console (Python).
public enum ReadingKind: String, Sendable, Codable, CaseIterable {
    case speed          // km/h
    case incline        // %
    case watts          // W
    case cadence        // rpm
    case resistance     // level
    case heartRate = "heart_rate" // bpm
}

/// One value from one broadcast line.
public struct Reading: Sendable, Equatable {
    public let kind: ReadingKind
    public let value: Double

    public init(kind: ReadingKind, value: Double) {
        self.kind = kind
        self.value = value
    }
}

/// Latest known value of everything a console has reported.
public struct ConsoleState: Sendable, Equatable {
    public var speedKph: Double?
    public var inclinePercent: Double?
    public var watts: Double?
    public var cadenceRPM: Double?
    public var resistance: Double?
    public var heartRateBPM: Double?

    public init() {}

    public mutating func apply(_ reading: Reading) {
        switch reading.kind {
        case .speed: speedKph = reading.value
        case .incline: inclinePercent = reading.value
        case .watts: watts = reading.value
        case .cadence: cadenceRPM = reading.value
        case .resistance: resistance = reading.value
        case .heartRate: heartRateBPM = reading.value
        }
    }
}
