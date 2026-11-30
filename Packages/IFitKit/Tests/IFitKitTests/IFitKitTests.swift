import Foundation
import XCTest
@testable import IFitKit

final class ParserTests: XCTestCase {
    private struct Vector: Decodable {
        struct Expected: Decodable {
            let speed_kph: Double
            let incline_percent: Double?
        }

        let model: String
        let frame: String
        let expected: Expected?
    }

    /// Every vector was decoded by the Python parser in python-ifit-ble; the
    /// Swift parser must agree with it exactly.
    func testMatchesPythonParser() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "vectors", withExtension: "json"))
        let vectors = try JSONDecoder().decode([Vector].self, from: Data(contentsOf: url))
        XCTAssertGreaterThan(vectors.count, 100)
        for vector in vectors {
            let state = TelemetryParser.parse(model: vector.model, data: Data(hexString: vector.frame))
            let context = "\(vector.model) \(vector.frame)"
            guard let expected = vector.expected else {
                XCTAssertNil(state, context)
                continue
            }
            let parsed = try XCTUnwrap(state, context)
            XCTAssertEqual(parsed.speedKph, expected.speed_kph, accuracy: 0.0001, context)
            if let incline = expected.incline_percent {
                XCTAssertEqual(try XCTUnwrap(parsed.inclinePercent, context), incline, accuracy: 0.0001, context)
            } else {
                XCTAssertNil(parsed.inclinePercent, context)
            }
        }
    }

    func testDecodesSpeedAndIncline() throws {
        var bytes: [UInt8] = [0x00, 0x12, 0x01, 0x04, 0x02, 0x2E, 0, 0, 0, 0, 0x25, 0x03, 0xFA, 0x00]
        bytes += Array(repeating: 0, count: 6)
        let state = try XCTUnwrap(TelemetryParser.parse(model: "proform_treadmill_995i", data: Data(bytes)))
        XCTAssertEqual(state.speedKph, 8.05, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(state.inclinePercent), 2.5, accuracy: 0.0001)
    }
}

final class ProfileTests: XCTestCase {
    func testProfilesAreComplete() {
        XCTAssertEqual(TreadmillProfile.all.first?.key, "default")
        XCTAssertEqual(Set(TreadmillProfile.all.map(\.key)).count, TreadmillProfile.all.count)
        for profile in TreadmillProfile.all {
            XCTAssertFalse(profile.initFrames.isEmpty, profile.key)
            XCTAssertFalse(profile.poll.isEmpty, profile.key)
            XCTAssertTrue(profile.poll.allSatisfy { !$0.isEmpty }, profile.key)
            XCTAssertTrue(profile.initFrames.allSatisfy { (1...20).contains($0.data.count) }, profile.key)
        }
    }

    func testLookup() {
        XCTAssertEqual(TreadmillProfile.named("proform_treadmill_carbon_tls")?.name, "Proform Carbon TLS")
        XCTAssertNil(TreadmillProfile.named("nope"))
        XCTAssertEqual(TreadmillProfile.fallback.key, "default")
    }

    func testHex() {
        XCTAssertEqual([UInt8](Data(hexString: "fe020802")), [0xFE, 0x02, 0x08, 0x02])
    }

    func testTreadmillNames() {
        XCTAssertTrue(IFit.isTreadmill(name: "I_TL123"))
        XCTAssertTrue(IFit.isTreadmill(name: "I_IT"))
        XCTAssertFalse(IFit.isTreadmill(name: "Phone"))
        XCTAssertFalse(IFit.isTreadmill(name: nil))
    }
}
