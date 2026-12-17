import Foundation

/// Decoding of the Wacom Intuos (2015, "Intuos PT M 2") USB reports, product 0x033E (CTH-690).
///
/// No Apple or Wacom code is used. The byte layout was measured on this tablet with the `hidprobe`
/// tool (see README) and cross-checked against the public protocol description in the Linux
/// kernel's wacom driver (feature table entry 0x33E, type INTUOSHT2; Intuos pen packets).
public enum WacomProtocol {
    public static let vendorID = 0x056A
    public static let productIDs: Set<Int> = [0x033E]

    /// Pen interface: vendor usage page 0xFF0D. Writing feature report 2 = 2 switches it from
    /// mouse emulation to full "Wacom mode" (absolute coordinates + 2048 pressure levels).
    public static let penUsagePage = 0xFF0D
    public static let modeFeatureReport: [UInt8] = [0x02, 0x02]
    /// Pad/touch interface: vendor usage page 0xFF00, report 2.
    public static let padUsagePage = 0xFF00

    public static let maxX = 21600
    public static let maxY = 13500
    public static let maxPressure = 2047

    public struct PenSample: Equatable {
        public var x: Int          // 0...maxX
        public var y: Int          // 0...maxY
        public var pressure: Int   // 0...maxPressure
        public var lowerButton: Bool
        public var upperButton: Bool
        public var distance: Int   // raw hover distance, larger = closer on this model
    }

    public enum PenReport: Equatable {
        /// Pen came near the tablet. `toolID` identifies the pen model, bit 3 set means eraser end.
        case enterProximity(toolID: Int, serial: Int, isEraser: Bool)
        /// Pen still detected but too far away for coordinates.
        case inRange
        case leaveProximity
        case sample(PenSample)
        case ignored
    }

    public static func parsePen(_ d: [UInt8]) -> PenReport {
        guard d.count >= 10, d[0] == 0x10 || d[0] == 0x02 else { return .ignored }
        let s = d[1]
        if s & 0xFC == 0xC0 {
            let id = (Int(d[2]) << 4) | (Int(d[3]) >> 4) | (Int(d[7] & 0x0F) << 16) | (Int(d[8] & 0xF0) << 8)
            let serial = (Int(d[3] & 0x0F) << 28) | (Int(d[4]) << 20) | (Int(d[5]) << 12) | (Int(d[6]) << 4) | (Int(d[7]) >> 4)
            return .enterProximity(toolID: id, serial: serial, isEraser: id & 0x0008 != 0)
        }
        if s & 0xFE == 0x20 { return .inRange }
        if s & 0xFE == 0x80 { return .leaveProximity }
        let type = (s >> 1) & 0x0F
        // Packet types 0-3 are the general pen packet; the low "type" bits double as the side buttons.
        guard type <= 0x03 else { return .ignored }   // 0x04/0x05/0x0A are mouse/airbrush tools
        let x = ((Int(d[2]) << 8 | Int(d[3])) << 1) | Int((d[9] >> 1) & 1)
        let y = ((Int(d[4]) << 8 | Int(d[5])) << 1) | Int(d[9] & 1)
        let pressure = (Int(d[6]) << 3) | (Int(d[7] & 0xC0) >> 5) | Int(s & 1)
        return .sample(PenSample(x: x, y: y, pressure: pressure,
                                 lowerButton: s & 0x02 != 0, upperButton: s & 0x04 != 0,
                                 distance: Int(d[9] >> 2)))
    }

    /// ExpressKeys as a bit mask (bits 0...3), or nil if the report is not a button message.
    public static func parsePadButtons(_ d: [UInt8]) -> UInt8? {
        guard d.count >= 10, d[0] == 0x02 else { return nil }
        let count = Int(d[1] & 0x07)
        var result: UInt8?
        for i in 0..<count {
            let off = 2 + 8 * i
            guard off + 1 < d.count else { break }
            if d[off] == 0x80 { result = d[off + 1] & 0x0F }
        }
        return result
    }
}
