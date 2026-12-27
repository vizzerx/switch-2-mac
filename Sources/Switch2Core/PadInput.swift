/// Buttons in the bit order of report bytes 2, 3 and 4. The raw value is the
/// name used in mappings.json.
///
/// Sources for the bit layout: ndeadly/switch2_controller_research
/// hid_reports.md, espp PR #765, and the hardware capture in
/// mlstr0m/switch2bridge-macos issue #14.
public enum PadButton: String, CaseIterable, Sendable {
    case b = "B", a = "A", y = "Y", x = "X", r = "R", zr = "ZR", plus = "+", rightStick = "RS"
    case down = "DDOWN", right = "DRIGHT", left = "DLEFT", up = "DUP"
    case l = "L", zl = "ZL", minus = "-", leftStick = "LS"
    case home = "HOME", capture = "CAPT", gr = "GR", gl = "GL", c = "C"
}

public enum StickSide: String, CaseIterable, Sendable {
    case left, right
}

public enum StickDirection: String, CaseIterable, Sendable {
    case up, down, left, right
}

/// Anything on the controller that can hold a key.
public enum PadInput: Hashable, Sendable {
    case button(PadButton)
    case stick(StickSide, StickDirection)

    public static let allCases: [PadInput] =
        PadButton.allCases.map(PadInput.button)
        + StickSide.allCases.flatMap { side in
            StickDirection.allCases.map { PadInput.stick(side, $0) }
        }

    private static let indices = Dictionary(
        uniqueKeysWithValues: allCases.enumerated().map { ($1, $0) }
    )

    /// Position in `InputMask`: buttons first, then left and right stick.
    public var index: Int { Self.indices[self]! }
}

/// The set of inputs that are active, one bit per `PadInput`.
public struct InputMask: Equatable, Sendable {
    public var bits: UInt32

    static let buttonCount = PadButton.allCases.count
    static let buttonBits: UInt32 = (1 << UInt32(buttonCount)) - 1

    public init(bits: UInt32 = 0) { self.bits = bits }

    public init(_ inputs: PadInput...) {
        bits = inputs.reduce(0) { $0 | 1 << UInt32($1.index) }
    }

    public func contains(_ input: PadInput) -> Bool {
        bits & (1 << UInt32(input.index)) != 0
    }
}
