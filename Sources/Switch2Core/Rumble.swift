import Foundation

/// How strong the rumble of games is on the controller.
public enum RumbleStrength: String, CaseIterable, Sendable {
    case off, light, normal

    public var scale: Double {
        switch self {
        case .off: 0
        case .light: 0.45
        case .normal: 1
        }
    }
}

/// What a game asks of the two motors of the gamepad it sees.
public struct Rumble: Equatable, Sendable {
    /// The heavy and the light motor, from 0 to 1.
    public var low, high: Double
    /// Seconds, or nil until the next command.
    public var duration: Double?

    public static let off = Rumble(low: 0, high: 0)

    public init(low: Double, high: Double, duration: Double? = nil) {
        self.low = low
        self.high = high
        self.duration = duration
    }

    /// macOS asks for 100 ms at a time and again before they are over. Without
    /// some more, a late command would leave a gap.
    static let grace = 0.05

    private struct Line: Decodable {
        let type: String
        let intensities: [String: Double]?
        let durationMilliseconds: Double?
    }

    /// A line that `ojd virtual feed` prints, or nil for any other text.
    public init?(line: Data) {
        guard let line = try? JSONDecoder().decode(Line.self, from: line) else { return nil }
        switch line.type {
        case "SetRumble":
            func strength(_ motors: String...) -> Double {
                let strongest = motors.compactMap { line.intensities?[$0] }.max() ?? 0
                return min(max(strongest / 65535, 0), 1)
            }
            // The controller has no motors in its triggers
            self.init(
                low: strength("lowFrequency"), high: strength("highFrequency", "leftTrigger", "rightTrigger"),
                duration: line.durationMilliseconds.map { $0 / 1000 + Self.grace }
            )
        case "StopRumble": self = .off
        default: return nil
        }
    }
}

/// Turns rumble into the reports that keep the controller's actuators going.
///
/// Report 0x02, its encoding, the frequencies, the limit on the strength and the
/// interval are from SDL's SDL_hidapi_switch2.c (zlib license). Over Bluetooth
/// the same bytes go to a characteristic of their own, 42 of them and with 0
/// for the report ID: hid_reports.md in ndeadly/switch2_controller_research.
public struct RumbleSignal: Sendable {
    public enum Connection: Sendable { case usb, bluetooth }

    /// The controller needs a new report this often while it rumbles.
    public static let interval = 0.012
    public static let usbReportID: UInt8 = 0x02

    /// SDL: more might damage the controller.
    private static let limit = 29_000.0
    private static let lowFrequency: UInt16 = 0x112, highFrequency: UInt16 = 0x187
    /// More than one, as a report may get lost.
    private static let stopReports = 3
    /// A game that hangs or crashes does not stop its rumble.
    static let longest = 30.0

    private var low: UInt16 = 0, high: UInt16 = 0
    private var end = 0.0
    private var stopsLeft = 0
    private var sequence: UInt8 = 0

    public init() {}

    public var isOver: Bool { low == 0 && high == 0 && stopsLeft == 0 }

    /// `now` is in seconds, from any clock that only moves forward.
    public mutating func play(_ rumble: Rumble, scale: Double, at now: Double) {
        low = UInt16(rumble.low * scale * Self.limit)
        high = UInt16(rumble.high * scale * Self.limit)
        end = now + min(rumble.duration ?? Self.longest, Self.longest)
        if low != 0 || high != 0 { stopsLeft = Self.stopReports }
    }

    /// The report to send now, or nil once the controller is at rest.
    public mutating func next(at now: Double, over connection: Connection) -> [UInt8]? {
        if now >= end { (low, high) = (0, 0) }
        if low == 0, high == 0 {
            guard stopsLeft > 0 else { return nil }
            stopsLeft -= 1
        }
        let actuator = [0x50 | sequence & 0x0F] + Self.encode(low: low, high: high)
        sequence &+= 1
        var report = [UInt8](repeating: 0, count: connection == .usb ? 64 : 42)
        report[0] = connection == .usb ? Self.usbReportID : 0
        report.replaceSubrange(0x01..<0x07, with: actuator)
        report.replaceSubrange(0x11..<0x17, with: actuator)
        return report
    }

    /// Two frequencies and strengths of ten bits each.
    static func encode(low: UInt16, high: UInt16) -> [UInt8] {
        [
            UInt8(truncatingIfNeeded: highFrequency),
            UInt8(truncatingIfNeeded: (high >> 4) & 0xFC | highFrequency >> 8 & 0x03),
            UInt8(truncatingIfNeeded: high >> 12 | lowFrequency << 4),
            UInt8(truncatingIfNeeded: low & 0xC0 | lowFrequency >> 4 & 0x3F),
            UInt8(truncatingIfNeeded: low >> 8),
        ]
    }
}
