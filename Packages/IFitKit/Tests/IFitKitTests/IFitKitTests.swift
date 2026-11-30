import Darwin
import Foundation
import XCTest
@testable import IFitKit

final class ParserTests: XCTestCase {
    private struct Vector: Decodable {
        struct Expected: Decodable {
            let kind: String
            let value: Double
        }

        let line: String
        let expected: Expected?
    }

    /// Every vector was parsed by ifit-console (Python); the Swift parser
    /// must agree with it exactly.
    func testMatchesPythonParser() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "vectors", withExtension: "json"))
        let vectors = try JSONDecoder().decode([Vector].self, from: Data(contentsOf: url))
        XCTAssertGreaterThan(vectors.count, 10)
        for vector in vectors {
            let reading = ConsoleParser.parse(line: vector.line)
            guard let expected = vector.expected else {
                XCTAssertNil(reading, vector.line)
                continue
            }
            let parsed = try XCTUnwrap(reading, vector.line)
            XCTAssertEqual(parsed.kind.rawValue, expected.kind, vector.line)
            XCTAssertEqual(parsed.value, expected.value, accuracy: 0.0001, vector.line)
        }
    }

    func testDatagramWithSeveralLines() {
        let readings = ConsoleParser.parse(datagram: Data("Changed KPH 6.4\nChanged Grade 1.5\njunk\n".utf8))
        XCTAssertEqual(readings, [Reading(kind: .speed, value: 6.4), Reading(kind: .incline, value: 1.5)])
    }

    func testStateAccumulates() {
        var state = ConsoleState()
        state.apply(Reading(kind: .speed, value: 6.4))
        state.apply(Reading(kind: .heartRate, value: 120))
        XCTAssertEqual(state.speedKph, 6.4)
        XCTAssertEqual(state.heartRateBPM, 120)
        XCTAssertNil(state.inclinePercent)
    }
}

final class ListenerTests: XCTestCase {
    /// A real UDP round trip on localhost.
    func testReceivesReadings() throws {
        let received = expectation(description: "reading")
        let listener = ConsoleListener(port: 0) { host, readings in
            XCTAssertEqual(host, "127.0.0.1")
            XCTAssertEqual(readings, [Reading(kind: .speed, value: 7.2)])
            received.fulfill()
        }
        try listener.start()
        defer { listener.stop() }
        let port = try XCTUnwrap(listener.boundPort)

        let sender = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        defer { close(sender) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        for message in ["no reading here", "Changed KPH 7.2"] {
            let bytes = Array(message.utf8)
            _ = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(sender, bytes, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        wait(for: [received], timeout: 2)
    }
}
