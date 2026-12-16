import XCTest

/// Reports below were recorded from a real CTH-690 (pen LP-190) on macOS 27.2.1.
final class WacomProtocolTests: XCTestCase {
    private func hex(_ s: String) -> [UInt8] { s.split(separator: " ").map { UInt8($0, radix: 16)! } }

    func testEnterProximity() {
        XCTAssertEqual(WacomProtocol.parsePen(hex("10 c2 8e 25 98 1e aa 80 00 00")),
                       .enterProximity(toolID: 0x8E2, serial: 0x5981EAA8, isEraser: false))
    }

    func testEraserBit() {
        guard case let .enterProximity(id, _, eraser) = WacomProtocol.parsePen(hex("10 c2 8e a5 98 1e aa 80 00 00")) else {
            return XCTFail("expected enter")
        }
        XCTAssertEqual(id, 0x8EA); XCTAssertTrue(eraser)
    }

    func testRangeAndLeave() {
        XCTAssertEqual(WacomProtocol.parsePen(hex("10 20 00 00 00 00 00 00 00 00")), .inRange)
        XCTAssertEqual(WacomProtocol.parsePen(hex("10 80 00 00 00 00 00 00 00 00")), .leaveProximity)
    }

    func testHoverSample() {
        guard case let .sample(s) = WacomProtocol.parsePen(hex("10 a0 08 a8 0a cb 00 00 00 a6")) else { return XCTFail() }
        XCTAssertEqual(s.x, (0x08A8 << 1) | 1)
        XCTAssertEqual(s.y, (0x0ACB << 1) | 0)
        XCTAssertEqual(s.pressure, 0)
        XCTAssertFalse(s.lowerButton); XCTAssertFalse(s.upperButton)
    }

    func testPressureAndButton() {
        guard case let .sample(s) = WacomProtocol.parsePen(hex("10 e3 04 78 0d a1 66 c0 00 ff")) else { return XCTFail() }
        XCTAssertEqual(s.pressure, (0x66 << 3) | 0x06 | 1)   // 823
        XCTAssertTrue(s.lowerButton)
        XCTAssertFalse(s.upperButton)
        XCTAssertLessThanOrEqual(s.x, WacomProtocol.maxX)
        XCTAssertLessThanOrEqual(s.y, WacomProtocol.maxY)
    }

    func testStatusReportIgnored() {
        XCTAssertEqual(WacomProtocol.parsePen(hex("c0 00 00 00 00 00 00 00 40 01")), .ignored)
    }

    func testExpressKeys() {
        let base = "02 01 80 %@ 00 00 00 00 00 00 00 00 00 00 00 00"
        for (byte, mask) in [("01", 1), ("02", 2), ("04", 4), ("08", 8), ("00", 0)] {
            XCTAssertEqual(WacomProtocol.parsePadButtons(hex(String(format: base, byte))), UInt8(mask))
        }
        XCTAssertNil(WacomProtocol.parsePadButtons(hex("10 e0 00 00 00 00 00 00 00 00")))
    }
}
