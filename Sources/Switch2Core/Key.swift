/// A physical key, identified by its ANSI virtual key code.
///
/// Key codes name a position on the keyboard, so what the bridge sends does not
/// depend on the active keyboard layout.
public struct Key: Hashable, Sendable {
    public let code: UInt8

    /// Nil for codes past the range macOS keyboards use.
    public init?(code: Int) {
        guard (0..<128).contains(code) else { return nil }
        self.code = UInt8(code)
    }

    private init(_ code: UInt8) { self.code = code }

    /// Reads the notation of mappings.json: a single character, `<name>` or
    /// `<key:N>` for a code without a name.
    public init?(token: String) {
        if let code = Self.codes[token] ?? Self.codes[token.lowercased()] {
            self.init(code)
        } else if let base = Self.shifted[token], let code = Self.codes[base] {
            self.init(code)  // games expect the bare key, not shift plus the key
        } else if token.hasPrefix("<key:"), token.hasSuffix(">"),
                  let number = Int(token.dropFirst(5).dropLast()), let key = Key(code: number) {
            self = key
        } else {
            return nil
        }
    }

    public var token: String { Self.tokens[code] ?? "<key:\(code)>" }

    /// Short name for display, such as "E", "↑" or "Return".
    public var label: String {
        let token = token
        if let name = Self.labels[token] { return name }
        if token.count == 1 { return token.uppercased() }
        if token.hasPrefix("<key:") { return "Key \(code)" }
        return token.dropFirst().dropLast().uppercased()  // function keys
    }

    /// The character an ANSI keyboard types for this key, if it types one.
    var character: String? {
        let token = token
        return token.count == 1 ? token : nil
    }

    private static let codes: [String: UInt8] = {
        var codes: [String: UInt8] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
            "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19,
            "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28,
            "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38,
            "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47,
            "`": 50,
            "<enter>": 0x24, "<tab>": 0x30, "<space>": 0x31, "<backspace>": 0x33, "<esc>": 0x35,
            "<cmd>": 0x37, "<shift>": 0x38, "<alt>": 0x3A, "<ctrl>": 0x3B,
            "<rcmd>": 0x36, "<rshift>": 0x3C, "<ralt>": 0x3D, "<rctrl>": 0x3E,
            "<home>": 0x73, "<pageup>": 0x74, "<delete>": 0x75, "<end>": 0x77, "<pagedown>": 0x79,
            "<left>": 0x7B, "<right>": 0x7C, "<down>": 0x7D, "<up>": 0x7E,
        ]
        let functionKeys: [UInt8] = [
            0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D,
            0x67, 0x6F, 0x69, 0x6B, 0x71, 0x6A, 0x40, 0x4F, 0x50, 0x5A,
        ]
        for (index, code) in functionKeys.enumerated() { codes["<f\(index + 1)>"] = code }
        return codes
    }()

    private static let tokens = Dictionary(uniqueKeysWithValues: codes.map { ($1, $0) })

    private static let shifted: [String: String] = [
        "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8",
        "(": "9", ")": "0", "_": "-", "+": "=", "{": "[", "}": "]", "|": "\\", ":": ";",
        "\"": "'", "<": ",", ">": ".", "?": "/", "~": "`", " ": "<space>",
    ]

    private static let labels: [String: String] = [
        "<up>": "↑", "<down>": "↓", "<left>": "←", "<right>": "→",
        "<space>": "Space", "<enter>": "Return", "<esc>": "Esc", "<tab>": "Tab",
        "<backspace>": "Delete", "<delete>": "Forward Delete", "<home>": "Home", "<end>": "End",
        "<pageup>": "Page Up", "<pagedown>": "Page Down",
        "<shift>": "⇧ Shift", "<ctrl>": "⌃ Control", "<alt>": "⌥ Option", "<cmd>": "⌘ Command",
        "<rshift>": "Right ⇧", "<rctrl>": "Right ⌃", "<ralt>": "Right ⌥", "<rcmd>": "Right ⌘",
    ]
}

/// A set of keys, one bit per key code.
public struct KeySet: Equatable, Sendable {
    // Two halves because UInt128 needs macOS 15
    private var bits = SIMD2<UInt64>()

    public init() {}

    public var isEmpty: Bool { bits == .zero }

    public func contains(_ key: Key) -> Bool { bits & Self.bit(key) != .zero }
    mutating func insert(_ key: Key) { bits |= Self.bit(key) }
    mutating func remove(_ key: Key) { bits &= ~Self.bit(key) }

    func subtracting(_ other: KeySet) -> KeySet {
        var result = self
        result.bits &= ~other.bits
        return result
    }

    func intersection(_ other: KeySet) -> KeySet {
        var result = self
        result.bits &= other.bits
        return result
    }

    func forEach(_ body: (Key) -> Void) {
        for half in 0..<2 {
            var rest = bits[half]
            while rest != 0 {
                body(Key(code: half * 64 + rest.trailingZeroBitCount)!)
                rest &= rest - 1
            }
        }
    }

    private static func bit(_ key: Key) -> SIMD2<UInt64> {
        var bits = SIMD2<UInt64>()
        bits[Int(key.code) / 64] = 1 << UInt64(key.code % 64)
        return bits
    }
}
