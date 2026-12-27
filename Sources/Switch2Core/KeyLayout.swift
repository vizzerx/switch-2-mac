/// What one input is set to. An input without a binding is inherited.
public enum KeyBinding: Hashable, Sendable {
    case unmapped
    case key(Key)
}

/// Bindings as written in mappings.json: complete for the default layout,
/// partial for a profile.
public struct KeyLayout: Equatable, Sendable {
    public static let defaultThreshold = 0.5
    public static let thresholdRange = 0.1...0.9

    public var bindings: [PadInput: KeyBinding]
    public var threshold: Double?

    public init(bindings: [PadInput: KeyBinding] = [:], threshold: Double? = nil) {
        self.bindings = bindings
        self.threshold = threshold
    }

    /// Fills in from `base` whatever this layout leaves out.
    public func resolved(over base: KeyLayout = KeyLayout()) -> ResolvedLayout {
        ResolvedLayout(
            keys: PadInput.allCases.map { input in
                if case .key(let key) = bindings[input] ?? base.bindings[input] { key } else { nil }
            },
            threshold: Float(threshold ?? base.threshold ?? Self.defaultThreshold)
        )
    }
}

/// A complete layout in the form the engine reads.
public struct ResolvedLayout: Equatable, Sendable {
    /// Indexed by `PadInput.index`.
    var keys: [Key?]
    public var threshold: Float

    public func key(for input: PadInput) -> Key? { keys[input.index] }

    func keys(for mask: InputMask) -> KeySet {
        var result = KeySet()
        var rest = mask.bits
        while rest != 0 {
            if let key = keys[rest.trailingZeroBitCount] { result.insert(key) }
            rest &= rest - 1
        }
        return result
    }
}
