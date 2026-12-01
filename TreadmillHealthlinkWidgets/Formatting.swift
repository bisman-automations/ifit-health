import Foundation

/// Distance in the user's units (miles in the US), like the Fitness app.
func formattedDistance(_ km: Double, digits: Int = 2) -> String {
    Measurement(value: km, unit: UnitLength.kilometers)
        .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(digits))))
}

/// Speed in the user's units (mph in the US).
func formattedSpeed(_ kph: Double) -> String {
    Measurement(value: kph, unit: UnitSpeed.kilometersPerHour)
        .formatted(.measurement(width: .abbreviated, usage: .general, numberFormatStyle: .number.precision(.fractionLength(1))))
}
