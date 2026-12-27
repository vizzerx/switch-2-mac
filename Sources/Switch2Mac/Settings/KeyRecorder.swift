import AppKit
import Switch2Core
import SwiftUI

/// Captures the next key press for one input at a time.
@MainActor @Observable
final class KeyRecorder {
    private(set) var input: PadInput?
    @ObservationIgnored private var monitor: Any?

    func record(_ input: PadInput, completion: @escaping (Key) -> Void) {
        cancel()
        self.input = input
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            guard let self else { return event }
            switch event.type {
            case .keyDown:
                break
            case .flagsChanged where Self.isModifierPress(event):
                break
            case .flagsChanged:
                return nil
            default:
                // A click elsewhere cancels. Later, so a click on the same button does not start again.
                Task { self.cancel() }
                return event
            }
            if let key = Key(code: Int(event.keyCode)) { completion(key) }
            cancel()
            return nil
        }
    }

    func cancel() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        input = nil
    }

    /// Caps Lock and Fn are left out because they do not report normal presses.
    private static func isModifierPress(_ event: NSEvent) -> Bool {
        let flag: NSEvent.ModifierFlags = switch event.keyCode {
        case 0x38, 0x3C: .shift
        case 0x3B, 0x3E: .control
        case 0x3A, 0x3D: .option
        case 0x37, 0x36: .command
        default: []
        }
        return !flag.isEmpty && event.modifierFlags.contains(flag)
    }
}
