import Foundation

/// Treadmill numbers in one unit system, chosen from the user's region like
/// the Fitness app: miles, mph and feet in the US; kilometres, km/h and
/// metres elsewhere. Distance always stays in miles or kilometres, so a short
/// workout shows "0.07 mi" rather than switching to feet.
enum Units {
    static var usesMetric: Bool { Locale.current.measurementSystem == .metric }

    static func distance(_ km: Double, digits: Int = 2) -> String {
        let value = Measurement(value: km, unit: UnitLength.kilometers)
            .converted(to: usesMetric ? .kilometers : .miles)
        return value.formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(digits))))
    }

    static func speed(_ kph: Double) -> String {
        let value = Measurement(value: kph, unit: UnitSpeed.kilometersPerHour)
            .converted(to: usesMetric ? .kilometersPerHour : .milesPerHour)
        return value.formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))))
    }

    static func climb(_ meters: Double) -> String {
        let value = Measurement(value: meters, unit: UnitLength.meters)
            .converted(to: usesMetric ? .meters : .feet)
        return value.formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
    }
}
