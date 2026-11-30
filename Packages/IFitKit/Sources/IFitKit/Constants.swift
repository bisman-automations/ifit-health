import Foundation

/// iFIT BLE constants (from qdomyos-zwift, GPL-3.0).
public enum IFit {
    public static let serviceUUID = "00001533-1412-EFDE-1523-785FEABCD123"
    public static let writeCharacteristicUUID = "00001534-1412-EFDE-1523-785FEABCD123"
    public static let notifyCharacteristicUUID = "00001535-1412-EFDE-1523-785FEABCD123"

    /// Advertised name prefixes of iFIT treadmills.
    public static let namePrefixes = ["I_TL", "I_IT"]

    /// Seconds between handshake frames.
    public static let initDelay: Duration = .milliseconds(400)
    /// Seconds between keep-alive steps.
    public static let pollInterval: Duration = .milliseconds(200)
    /// How long to wait for a reply when a frame asks for one.
    public static let responseTimeout: Duration = .milliseconds(300)

    /// Whether an advertised BLE name looks like an iFIT treadmill.
    public static func isTreadmill(name: String?) -> Bool {
        guard let name, !name.isEmpty else { return false }
        return namePrefixes.contains { name.hasPrefix($0) } || name.uppercased().contains("_IFIT TREADMILL")
    }
}
