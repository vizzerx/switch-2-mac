/// Battery state from byte 1 of input report 0x09.
///
/// Source: hid_reports.md in ndeadly/switch2_controller_research.
public struct PowerInfo: Equatable, Sendable {
    public static let maximumLevel = 9

    /// 0 to 9.
    public var level: Int
    public var isPluggedIn: Bool
    public var isCharging: Bool

    public init(level: Int, isPluggedIn: Bool = false, isCharging: Bool = false) {
        self.level = level
        self.isPluggedIn = isPluggedIn
        self.isCharging = isCharging
    }

    /// Nil when the level is out of range, so the byte means something else.
    public init?(reportByte byte: UInt8) {
        let level = Int(byte >> 2 & 0x0F)
        guard level <= Self.maximumLevel else { return nil }
        self.init(level: level, isPluggedIn: byte & 1 != 0, isCharging: byte & 2 != 0)
    }

    /// To the nearest ten, as the controller only reports ten steps.
    public var percent: Int { Int((Double(level) / Double(Self.maximumLevel) * 10).rounded()) * 10 }

    public var isLow: Bool { level <= 1 && !isPluggedIn }

    /// The battery values of the DSU protocol, 1 (dying) to 5 (full).
    var dsuValue: UInt8 {
        if isCharging { return 0xEE }
        if isPluggedIn, level == Self.maximumLevel { return 0xEF }
        return UInt8(1 + level / 2)
    }
}
