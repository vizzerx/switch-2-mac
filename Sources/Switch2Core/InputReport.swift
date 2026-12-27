/// One decoded input report: buttons plus the raw 12-bit stick readings.
public struct InputReport: Equatable, Sendable {
    /// Bytes needed to decode the buttons and both sticks.
    public static let minimumLength = 11

    public var buttons: InputMask
    public var leftX, leftY, rightX, rightY: UInt16

    /// Nil when the report is too short to be an input report.
    public init?(_ bytes: UnsafeRawBufferPointer) {
        guard bytes.count >= Self.minimumLength else { return nil }
        let raw = UInt32(bytes[2]) | UInt32(bytes[3]) << 8 | UInt32(bytes[4]) << 16
        buttons = InputMask(bits: raw & InputMask.buttonBits)
        (leftX, leftY) = unpack12BitPair(bytes[5], bytes[6], bytes[7])
        (rightX, rightY) = unpack12BitPair(bytes[8], bytes[9], bytes[10])
    }

    public init?(_ bytes: [UInt8]) {
        guard let report = bytes.withUnsafeBytes({ InputReport($0) }) else { return nil }
        self = report
    }
}

/// Three bytes to two 12-bit values, the packing used by reports and calibration.
func unpack12BitPair(_ a: UInt8, _ b: UInt8, _ c: UInt8) -> (UInt16, UInt16) {
    (UInt16(a) | UInt16(b & 0x0F) << 8, UInt16(b >> 4) | UInt16(c) << 4)
}

/// Stick positions in -1...1, up and right positive.
public struct StickAxes: Equatable, Sendable {
    public var leftX, leftY, rightX, rightY: Float

    public init(leftX: Float = 0, leftY: Float = 0, rightX: Float = 0, rightY: Float = 0) {
        self.leftX = leftX
        self.leftY = leftY
        self.rightX = rightX
        self.rightY = rightY
    }
}
