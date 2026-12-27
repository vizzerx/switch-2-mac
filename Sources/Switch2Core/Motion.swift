/// Accelerometer (g) and gyroscope (degrees per second) in the axes of the DSU protocol.
public struct Motion: Equatable, Sendable {
    public var accelerationX, accelerationY, accelerationZ: Float
    public var pitch, yaw, roll: Float

    /// Bytes in input report 0x05, which has the motion data at 0x2A.
    static let reportLength = 0x3C
    private static let accelerationScale: Float = 8 / 32767
    private static let rotationScale: Float = 2000 / 32767

    /// Decodes input report 0x05. Nil when it is too short or has no motion data.
    ///
    /// Layout and ranges: hid_reports.md in ndeadly/switch2_controller_research.
    /// The axes follow from SDL's SDL_hidapi_switch2.c and Dolphin, which names
    /// the directions of both the SDL and the DSU axes.
    public init?(_ bytes: UnsafeRawBufferPointer, bias: GyroBias = GyroBias()) {
        guard bytes.count >= Self.reportLength, bytes[0x30..<0x3C].contains(where: { $0 != 0 }) else { return nil }
        func value(_ offset: Int) -> Float {
            Float(Int16(bitPattern: UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8))
        }
        accelerationX = -value(0x30) * Self.accelerationScale
        accelerationY = -value(0x34) * Self.accelerationScale
        accelerationZ = value(0x32) * Self.accelerationScale
        pitch = value(0x36) * Self.rotationScale - bias.x
        roll = value(0x38) * Self.rotationScale - bias.y
        yaw = bias.z - value(0x3A) * Self.rotationScale
    }
}

/// What the gyroscope reads at rest, in degrees per second on the controller's own axes.
public struct GyroBias: Equatable, Sendable {
    public var x: Float = 0, y: Float = 0, z: Float = 0

    public init() {}

    /// Three floats in radians per second after a temperature. Nil when a value
    /// is too large for a bias, as in blank memory.
    public init?(factoryBlock data: [UInt8]) {
        guard data.count >= ControllerCommand.gyroBlockLength else { return nil }
        func degrees(_ offset: Int) -> Float {
            let bits = (0..<4).reduce(UInt32(0)) { $0 | UInt32(data[offset + $1]) << UInt32(8 * $1) }
            return Float(bitPattern: bits) * 180 / .pi
        }
        (x, y, z) = (degrees(4), degrees(8), degrees(12))
        // False for NaN as well
        guard [x, y, z].allSatisfy({ abs($0) < 30 }) else { return nil }
    }
}
