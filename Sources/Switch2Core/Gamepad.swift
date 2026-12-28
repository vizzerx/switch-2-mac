import Foundation

/// What the controller is for games.
public enum OutputMode: String, CaseIterable, Sendable {
    /// Games see a game controller, so no keys are pressed.
    case controller
    case keys
}

/// The game controller that games see instead of the real one.
public struct Gamepad: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        /// Known to SDL, CrossOver and Apple's framework alike.
        case xbox
        /// Only for Apple's framework. SDL 3 games get no input from it.
        case xboxApple = "xbox-apple"
        case dualSense = "dualsense"

        /// What OpenJoystickDriver calls it.
        public var driverName: String {
            switch self {
            case .xbox: "sdl-compatible"
            case .xboxApple: "game-controller-compatible"
            case .dualSense: "dual-sense-compatible"
            }
        }
    }

    public var kind = Kind.xbox
    /// Whether A is A as printed, instead of the button in the same place.
    public var followsLetters = false
    /// The button that GL and GR stand for. Such a button of its own is not on a
    /// gamepad, so one that is missing here, or stands for itself, does nothing.
    public var backButtons: [PadButton: PadButton] = [:]

    public init() {}

    public static let backButtons: [PadButton] = [.gl, .gr]
    /// What GL and GR can stand for: everything a gamepad has.
    public static let backButtonChoices: [PadButton] = [
        .leftStick, .rightStick, .a, .b, .x, .y, .l, .r, .zl, .zr,
        .up, .down, .left, .right, .plus, .minus, .home, .capture,
    ]

    private static let names: [(PadButton, String)] = [
        (.l, "LeftShoulder"), (.r, "RightShoulder"), (.minus, "Back"), (.plus, "Start"), (.home, "Guide"),
        (.capture, "Capture"), (.leftStick, "LeftStickClick"), (.rightStick, "RightStickClick"),
    ]
    private static let dpad: [(PadButton, String)] = [
        (.up, "DpadUp"), (.down, "DpadDown"), (.left, "DpadLeft"), (.right, "DpadRight"),
    ]

    /// One line for `ojd virtual feed`: the whole state, with vertical axes growing downwards.
    public func frame(_ buttons: InputMask, _ axes: StickAxes) -> String {
        var buttons = buttons
        for (button, meaning) in backButtons where buttons.contains(.button(button)) {
            buttons.bits |= InputMask(.button(meaning)).bits
        }
        return line(buttons, axes)
    }

    private func line(_ buttons: InputMask, _ axes: StickAxes) -> String {
        func pressed(_ names: [(PadButton, String)]) -> String {
            names.filter { buttons.contains(.button($0.0)) }.map { "\"\($0.1)\"" }.joined(separator: ",")
        }
        // Three decimals are finer than the sticks
        func number(_ value: Float) -> String { String((Double(value) * 1000).rounded() / 1000 + 0) }
        let face: [(PadButton, String)] = followsLetters
            ? [(.a, "South"), (.b, "East"), (.x, "West"), (.y, "North")]
            : [(.b, "South"), (.a, "East"), (.y, "West"), (.x, "North")]
        let trigger = { (button: PadButton) in buttons.contains(.button(button)) ? "1" : "0" }
        return "{\"buttons\":[\(pressed(face + Self.names))],\"dpad\":[\(pressed(Self.dpad))],\"axes\":{"
            + "\"LeftStickX\":\(number(axes.leftX)),\"LeftStickY\":\(number(-axes.leftY)),"
            + "\"RightStickX\":\(number(axes.rightX)),\"RightStickY\":\(number(-axes.rightY)),"
            + "\"LeftTrigger\":\(trigger(.zl)),\"RightTrigger\":\(trigger(.zr))}}\n"
    }
}
