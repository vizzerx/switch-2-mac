import CoreGraphics

/// Receives the key transitions the engine decides on.
public protocol KeyOutput: Sendable {
    /// `held` is every key the bridge holds once this transition is applied.
    func send(_ key: Key, down: Bool, held: KeySet)
}

/// Posts key events to the system. Needs the Accessibility permission; without
/// it macOS drops the events silently.
public final class SystemKeyOutput: KeyOutput, @unchecked Sendable {
    // Only read after init, and CGEvent creation from a source is thread safe.
    private let source: CGEventSource?

    public init() {
        source = CGEventSource(stateID: .hidSystemState)
        // Otherwise the real keyboard and mouse go quiet for 0.25 s after each event
        source?.localEventsSuppressionInterval = 0
    }

    public func send(_ key: Key, down: Bool, held: KeySet) {
        makeEvent(key, down: down, held: held)?.post(tap: .cghidEventTap)
    }

    func makeEvent(_ key: Key, down: Bool, held: KeySet) -> CGEvent? {
        guard let event = CGEvent(
            keyboardEventSource: source, virtualKey: CGKeyCode(key.code), keyDown: down
        ) else { return nil }
        // Set explicitly: a modifier held on the real keyboard must not turn a
        // button press into a shortcut such as ⌘Q.
        let modifiers = Self.modifierFlags(held)
        event.flags = modifiers.union(Self.inherentFlags(key))
        // Apps that read characters instead of key codes get the ANSI character
        // whichever layout is active.
        if modifiers.isEmpty, let character = key.character {
            let units = Array(character.utf16)
            event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        }
        return event
    }

    /// Flags for each modifier key, with the device-dependent bit that tells
    /// left from right (IOLLEvent.h).
    private static let modifiers: [(key: Key, flags: UInt64)] = [
        ("<shift>", CGEventFlags.maskShift.rawValue | 0x02),
        ("<rshift>", CGEventFlags.maskShift.rawValue | 0x04),
        ("<ctrl>", CGEventFlags.maskControl.rawValue | 0x01),
        ("<rctrl>", CGEventFlags.maskControl.rawValue | 0x2000),
        ("<alt>", CGEventFlags.maskAlternate.rawValue | 0x20),
        ("<ralt>", CGEventFlags.maskAlternate.rawValue | 0x40),
        ("<cmd>", CGEventFlags.maskCommand.rawValue | 0x08),
        ("<rcmd>", CGEventFlags.maskCommand.rawValue | 0x10),
    ].map { (Key(token: $0.0)!, $0.1) }

    static let modifierKeys = modifiers.reduce(into: KeySet()) { $0.insert($1.key) }

    private static func modifierFlags(_ held: KeySet) -> CGEventFlags {
        guard !held.intersection(modifierKeys).isEmpty else { return [] }
        return CGEventFlags(rawValue: modifiers.reduce(0) {
            held.contains($1.key) ? $0 | $1.flags : $0
        })
    }

    /// Flags a real keyboard reports for the key itself.
    private static func inherentFlags(_ key: Key) -> CGEventFlags {
        switch key.code {
        case 0x7B...0x7E: [.maskNumericPad, .maskSecondaryFn]  // arrows
        case 0x60...0x65, 0x67, 0x69...0x6B, 0x6D, 0x6F, 0x71, 0x73...0x7A, 0x40, 0x4F, 0x50, 0x5A:
            .maskSecondaryFn  // function and navigation keys
        default: []
        }
    }
}
