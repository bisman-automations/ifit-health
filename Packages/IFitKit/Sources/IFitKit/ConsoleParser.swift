import Foundation

/// Parse the log lines QZ Companion broadcasts from iFIT consoles.
///
/// Swift port of `ifit_console.parser` (python-ifit-console).
/// `Tests/IFitKitTests/Resources/vectors.json` is generated from the Python
/// parser (`tools/emit_vectors.py` there), so the two stay identical.
public enum ConsoleParser {
    /// UDP port QZ Companion broadcasts to.
    public static let port: UInt16 = 8002

    private static let markers: [(String, ReadingKind)] = [
        ("Changed Actual KPH", .speed),
        ("Changed KPH", .speed),
        ("Kph changed", .speed),
        ("Changed Actual Grade", .incline),
        ("Changed Grade", .incline),
        ("Grade changed", .incline),
        ("Changed Watts", .watts),
        ("Watts changed", .watts),
        ("Changed RPM", .cadence),
        ("Changed Resistance", .resistance),
    ]

    private static func number(_ token: Substring) -> Double? {
        let text = token.trimmingCharacters(in: .whitespaces)
        guard text.range(of: #"^-?\d+([.,]\d+)?$"#, options: .regularExpression) != nil else {
            return nil
        }
        return Double(text.replacingOccurrences(of: ",", with: "."))
    }

    /// The reading in one broadcast line, or nil if it has none.
    public static func parse(line raw: String) -> Reading? {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }
        let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" })

        if line.contains("HeartRateDataUpdate") {
            guard fields.count > 14 else { return nil }
            for index in [14, 10] {
                if let bpm = number(fields[index]), bpm > 0 {
                    return Reading(kind: .heartRate, value: bpm)
                }
            }
            return nil
        }

        for (marker, kind) in markers where line.contains(marker) {
            guard let last = fields.last, let value = number(last) else { return nil }
            if kind == .speed, value < 0 { return nil }
            return Reading(kind: kind, value: value)
        }
        return nil
    }

    /// Every reading in one datagram (normally one line).
    public static func parse(datagram: Data) -> [Reading] {
        let text = String(decoding: datagram, as: UTF8.self)
        return text.split(whereSeparator: \.isNewline).compactMap { parse(line: String($0)) }
    }
}
