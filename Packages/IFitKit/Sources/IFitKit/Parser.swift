import Foundation

/// Decode iFIT treadmill telemetry notifications.
///
/// Swift port of `ifit_ble.parser` (python-ifit-ble), itself ported from
/// `proformtreadmill::characteristicChanged` in qdomyos-zwift (GPL-3.0).
/// `Tests/IFitKitTests/Resources/vectors.json` is generated from the Python
/// parser, so the two stay in step.
///
/// Telemetry is a 20-byte notification:
/// `00 12 01 04 | 02 TT | .. .. .. .. | speed (u16 LE, 1/100 km/h) |
/// incline (i16 LE, 1/100 %) | bytes 14-15 | ...`
public enum TelemetryParser {
    private static let header: [UInt8] = [0x00, 0x12, 0x01, 0x04]

    /// Models that only report telemetry in frames with byte 4 == 0x02 and
    /// byte 5 in the set.
    private static let frameTypes: [(models: Set<String>, types: Set<UInt8>)] = [
        (
            [
                "nordictrack10", "nordictrackt70", "proform_treadmill_1800i",
                "proform_treadmill_z1300i", "proform_treadmill_705_cst",
                "proform_treadmill_705_cst_V78_239", "proform_treadmill_8_0",
                "proform_treadmill_9_0", "nordictrack_incline_trainer_x7i",
                "nordictrack_incline_trainer_x7i_ntl15010_0",
                "nordictrack_incline_trainer_x7i_netl18716_0",
                "proform_treadmill_sport_8_5", "proform_treadmill_505_cst",
                "proform_505_cst_80_44", "proform_proshox2", "proform_595i_proshox2",
                "proform_performance_300i", "proform_performance_400i",
                "proform_treadmill_705_cst_V80_44",
            ],
            [0x31, 0x34]
        ),
        (
            ["proform_trainer_8_0_pftl59721_int_0", "proform_trainer_8_0_pftl59721_0"],
            [0x2E, 0x2F]
        ),
        (
            [
                "norditrack_s25i_treadmill", "nordictrack_treadmill_ultra_le",
                "nordictrack_treadmill_commercial_le", "proform_treadmill_carbon_tls",
                "proform_carbon_tlx_treadmill", "proform_carbon_tlx_v84_314_treadmill",
                "proform_carbon_tl_PFTL59723_6", "freemotion_t10_9b_hci",
            ],
            [0x2F]
        ),
        (
            [
                "nordictrack_t65s_treadmill", "nordictrack_t65s_treadmill_81_miles",
                "proform_pro_1000_treadmill", "nordictrack_t65s_83_treadmill",
                "nordictrack_s30_treadmill", "nordictrack_s20_treadmill",
                "proform_treadmill_se", "proform_cadence_lt", "proform_8_5_treadmill",
                "nordictrack_treadmill_exp_5i", "proform_carbon_tl",
                "nordictrack_s20i_treadmill", "proform_treadmill_8_7",
                "proform_carbon_tl_PFTL59720", "proform_treadmill_575i",
                "nordictrack_tseries5_treadmill", "proform_carbon_tl_PFTL59722c",
                "proform_treadmill_1500_pro", "proform_treadmill_995i",
            ],
            [0x2E]
        ),
    ]

    /// Models whose frames ending in FF FF are padding.
    private static let trailingFFIsPadding: Set<String> = [
        "nordictrack_elite_800", "proform_proshox2", "proform_595i_proshox2",
        "proform_treadmill_sport_3_0", "proform_carbon_tlx_treadmill",
        "proform_carbon_tlx_v84_314_treadmill", "proform_carbon_tl_PFTL59723_6",
        "freemotion_t10_9b_hci",
    ]

    /// Models whose bytes 14-15 can legitimately exceed 3000.
    private static let largeWordOK: Set<String> = [
        "proform_treadmill_se", "nordictrack_s20i_treadmill",
        "nordictrack_tseries5_treadmill", "proform_treadmill_sport_3_0",
        "proform_carbon_tlx_treadmill", "proform_carbon_tlx_v84_314_treadmill",
        "proform_carbon_tl_PFTL59723_6", "freemotion_t10_9b_hci",
        "nordictrack_elite_800",
    ]

    /// Models that don't report incline.
    private static let noIncline: Set<String> = ["proform_cadence_lt"]

    /// The telemetry in `data`, or nil if it is not a telemetry frame.
    public static func parse(model: String, data: Data) -> TreadmillState? {
        let b = [UInt8](data)
        guard b.count == 20, Array(b[0..<4]) == header else { return nil }

        if model == "proform_treadmill_sport_70", b[5] == 0x1C, b[10...].allSatisfy({ $0 == 0 }) {
            return nil
        }
        if let types = frameTypes.first(where: { $0.models.contains(model) })?.types,
           b[4] != 0x02 || !types.contains(b[5]) {
            return nil
        }
        if b[12..<20].allSatisfy({ $0 == 0xFF }) { return nil }
        if trailingFFIsPadding.contains(model), b[18] == 0xFF, b[19] == 0xFF { return nil }

        let word = UInt16(b[14]) | UInt16(b[15]) << 8
        if word > 3000, !largeWordOK.contains(model) { return nil }

        let speed = Double(UInt16(b[10]) | UInt16(b[11]) << 8) / 100
        let incline: Double? = noIncline.contains(model)
            ? nil
            : Double(Int16(bitPattern: UInt16(b[12]) | UInt16(b[13]) << 8)) / 100
        return TreadmillState(speedKph: speed, inclinePercent: incline)
    }
}
