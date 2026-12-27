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

    /// Decodes input report 0x05, which has the buttons in another order.
    init?(motionReport bytes: UnsafeRawBufferPointer) {
        guard bytes.count >= 0x10 else { return nil }
        buttons = InputMask()
        for (offset, names) in Self.motionReportButtons.enumerated() {
            for (bit, button) in names.enumerated() where bytes[4 + offset] & 1 << UInt8(bit) != 0 {
                if let button { buttons.bits |= 1 << UInt32(PadInput.button(button).index) }
            }
        }
        (leftX, leftY) = unpack12BitPair(bytes[10], bytes[11], bytes[12])
        (rightX, rightY) = unpack12BitPair(bytes[13], bytes[14], bytes[15])
    }

    /// Bytes 4 to 7 of input report 0x05, from bit 0x01 up. Nil is a Joy-Con
    /// button or the headset. Source: the same hid_reports.md as `PadButton`.
    private static let motionReportButtons: [[PadButton?]] = [
        [.y, .x, .b, .a, nil, nil, .r, .zr],
        [.minus, .plus, .rightStick, .leftStick, .home, .capture, .c],
        [.down, .up, .right, .left, nil, nil, .l, .zl],
        [.gr, .gl],
    ]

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
