import Foundation
import os
import Testing
@testable import Switch2Core

@Suite struct GamepadTests {
    private func object(_ gamepad: Gamepad, _ buttons: InputMask, _ axes: StickAxes = StickAxes()) throws -> NSDictionary {
        let line = gamepad.frame(buttons, axes)
        #expect(line.hasSuffix("\n") && line.dropLast().allSatisfy { $0 != "\n" })
        return try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? NSDictionary)
    }

    @Test func buttonsKeepTheirPlaceUnlessLettersAreWanted() throws {
        var gamepad = Gamepad()
        let pressed = InputMask(.button(.a), .button(.x), .button(.minus), .button(.up))
        let places = try object(gamepad, pressed)
        #expect(places["buttons"] as? [String] == ["East", "North", "Back"] && places["dpad"] as? [String] == ["DpadUp"])
        gamepad.followsLetters = true
        #expect(try object(gamepad, pressed)["buttons"] as? [String] == ["South", "West", "Back"])
    }

    @Test func sticksPointDownAndTriggersAreFull() throws {
        let axes = StickAxes(leftX: 0.12345, leftY: 1, rightX: -1, rightY: -0.5)
        let sent = try #require(try object(Gamepad(), InputMask(.button(.zr)), axes)["axes"] as? [String: Double])
        #expect(sent == ["LeftStickX": 0.123, "LeftStickY": -1, "RightStickX": -1, "RightStickY": 0.5,
                         "LeftTrigger": 0, "RightTrigger": 1])
        // GL and GR stand for other buttons, or for themselves, which is nothing
        var gamepad = Gamepad()
        gamepad.backButtons = [.gl: .leftStick, .gr: .zr]
        let mapped = try object(gamepad, InputMask(.button(.gl), .button(.gr), .button(.a)))
        #expect(mapped["buttons"] as? [String] == ["East", "LeftStickClick"])
        #expect((mapped["axes"] as? [String: Double])?["RightTrigger"] == 1)
        gamepad.backButtons = [.gl: .gl]
        #expect(try object(gamepad, InputMask(.button(.gl)))["buttons"] as? [String] == [])
        // Buttons without a place on the gamepad
        let extra = try object(Gamepad(), InputMask(.button(.c), .button(.gl), .button(.gr)))
        #expect((extra["buttons"] as? [String]) == [])
    }

    @Test func engineLetsGoWhenTheGamepadEnds() {
        struct Silent: KeyOutput { func send(_ key: Key, down: Bool, held: KeySet) {} }
        let engine = InputEngine(layout: KeyLayout().resolved(), output: Silent())
        let seen = OSAllocatedUnfairLock(initialState: [InputMask]())
        engine.setGamepad { buttons, _ in seen.withLock { $0.append(buttons) } }
        let report: [UInt8] = [0, 0x20, 0x02, 0, 0, 0x00, 0x08, 0x80, 0x00, 0x08, 0x80, 0, 0]
        report.withUnsafeBytes { engine.process($0) }
        engine.setGamepad(nil)
        report.withUnsafeBytes { engine.process($0) }
        #expect(seen.withLock { $0 } == [InputMask(.button(.a)), InputMask()])
    }
}
