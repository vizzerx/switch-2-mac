import CoreGraphics
import os
import Testing
@testable import Switch2Core

@Suite struct InputEngineTests {
    let output = RecordingOutput()
    let engine: InputEngine

    init() {
        engine = InputEngine(layout: Configuration.standard.defaultLayout.resolved(), output: output)
    }

    /// The bit positions come from hardware captures, so they are spelled out.
    @Test(arguments: [
        (2, 0x01, PadButton.b), (2, 0x02, .a), (2, 0x04, .y), (2, 0x08, .x),
        (2, 0x10, .r), (2, 0x20, .zr), (2, 0x40, .plus), (2, 0x80, .rightStick),
        (3, 0x01, .down), (3, 0x02, .right), (3, 0x04, .left), (3, 0x08, .up),
        (3, 0x10, .l), (3, 0x20, .zl), (3, 0x40, .minus), (3, 0x80, .leftStick),
        (4, 0x01, .home), (4, 0x02, .capture), (4, 0x04, .gr), (4, 0x08, .gl), (4, 0x10, .c),
    ])
    func reportBits(byte: Int, bit: Int, button: PadButton) {
        var bytes = report()
        bytes[byte] = UInt8(bit)
        #expect(InputReport(bytes)?.buttons == InputMask(.button(button)))
    }

    @Test func undefinedBitsAreIgnored() {
        var bytes = report()
        bytes[4] = 0xE0
        engine.process(bytes)
        #expect(output.take() == [])
    }

    @Test func pressAndRelease() {
        engine.process(report(.a))
        engine.process(report(.a))
        engine.process(report())
        #expect(output.take() == ["+z", "-z"])
        engine.process(report(.c))
        #expect(output.take() == [], "C is unmapped by default")
        #expect(engine.snapshot.reportCount == 4)
    }

    @Test func shortReportIsIgnored() {
        engine.process([0, 1, 2])
        #expect(engine.snapshot.reportCount == 0)
    }

    @Test func stickFlipSwapsKeys() {
        engine.process(report(ly: 4000))
        engine.process(report(ly: 100))
        #expect(output.take() == ["+w", "-w", "+s"])
    }

    @Test func everyStickDirection() {
        let cases: [([UInt8], String)] = [
            (report(ly: 4095), "w"), (report(ly: 0), "s"), (report(lx: 0), "a"), (report(lx: 4095), "d"),
            (report(ry: 4095), "i"), (report(ry: 0), "k"), (report(rx: 0), "j"), (report(rx: 4095), "l"),
        ]
        for (bytes, key) in cases {
            engine.process(bytes)
            engine.process(report())
            #expect(output.take() == ["+\(key)", "-\(key)"])
        }
    }

    @Test func thresholdHasHysteresis() {
        func push(_ value: Double) { engine.process(report(ly: UInt16(2048 + value * 2048))) }
        push(0.45)
        #expect(output.take() == [])
        push(0.55)
        #expect(output.take() == ["+w"])
        push(0.45)
        #expect(output.take() == [])
        push(0.35)
        #expect(output.take() == ["-w"])
    }

    @Test func sharedKeyStaysDownUntilBothInputsAreReleased() {
        var layout = Configuration.standard.defaultLayout
        layout.bindings[.stick(.left, .up)] = .key(Key(token: "<up>")!)
        engine.setLayout(layout.resolved())
        engine.process(report(.up, ly: 4000))
        engine.process(report(ly: 4000))
        #expect(output.take() == ["+<up>"])
        engine.process(report())
        #expect(output.take() == ["-<up>"])
    }

    @Test func layoutChangeReleasesHeldKeys() {
        engine.process(report(.a))
        var layout = Configuration.standard.defaultLayout
        layout.bindings[.button(.a)] = .key(Key(token: "e")!)
        engine.setLayout(layout.resolved())
        #expect(output.take() == ["+z", "-z"])
        engine.process(report(.a))
        #expect(output.take() == ["+e"], "a button still down applies to the new layout")
    }

    @Test func suspendingReleasesAndSilencesKeys() {
        engine.process(report(.a))
        engine.setSuspended(true)
        engine.process(report(.a, .b))
        #expect(output.take() == ["+z", "-z"])
        #expect(engine.snapshot.active == InputMask(.button(.a), .button(.b)))
        engine.setSuspended(false)
        engine.process(report(.b))
        #expect(output.take() == ["+x"])
    }

    @Test func resetReleasesEverything() {
        engine.process(report(.a, .up))
        engine.reset()
        #expect(output.take().suffix(2).sorted() == ["-<up>", "-z"])
        #expect(engine.snapshot == InputEngine.Snapshot())
    }

    @Test func modifiersWrapTheKeysTheyModify() {
        var layout = Configuration.standard.defaultLayout
        layout.bindings[.button(.l)] = .key(Key(token: "<shift>")!)
        engine.setLayout(layout.resolved())
        engine.process(report(.a, .l))
        engine.process(report())
        #expect(output.take() == ["+<shift>", "+z", "-z", "-<shift>"])
    }

    // Blocks read from a real Pro Controller 2, published in the PROTOCOL.md of
    // kennethreitz/switch2bridge-macos.
    @Test func factoryCalibration() throws {
        let left = try #require(StickCalibration.Stick(factoryBlock: hex("b347837616612e6664")))
        #expect(left.x == AxisCalibration(center: 1971, positiveTravel: 1654, negativeTravel: 1582))
        #expect(left.y == AxisCalibration(center: 2100, positiveTravel: 1553, negativeTravel: 1606))
        let right = try #require(StickCalibration.Stick(factoryBlock: hex("60e884f1f56551f665")))
        #expect(right.x == AxisCalibration(center: 2144, positiveTravel: 1521, negativeTravel: 1617))

        #expect(left.x.value(1971) == 0)
        #expect(left.x.value(1971 + 1654) == 1)
        #expect(left.x.value(1971 - 1582) == -1)
        #expect(left.x.value(4095) == 1, "clamped past the travel")
    }

    @Test func unusableCalibrationIsRejected() {
        for block in [[UInt8](repeating: 0xFF, count: 9), [UInt8](repeating: 0, count: 9), [0, 0, 0, 0]] {
            #expect(StickCalibration.Stick(factoryBlock: block) == nil)
        }
        #expect(AxisCalibration().value(2048) == 0)
        #expect(AxisCalibration().value(0) == -1)
    }
}

@Suite struct ShortcutTests {
    let output = RecordingOutput()
    let count = OSAllocatedUnfairLock(initialState: 0)
    let engine: InputEngine

    init() {
        engine = InputEngine(
            layout: Configuration.standard.defaultLayout.resolved(), output: output, holdDuration: 0.2
        )
        engine.setShortcut(.gl) { [count] in count.withLock { $0 += 1 } }
    }

    private func wait(_ milliseconds: Int) async throws { try await Task.sleep(for: .milliseconds(milliseconds)) }

    @Test func holdingRunsTheActionOnceAndSendsNoKey() async throws {
        engine.process(report(.gl))
        try await wait(400)
        engine.process(report(.gl))
        engine.process(report())
        try await wait(300)
        #expect(count.withLock { $0 } == 1)
        #expect(output.take() == [])
    }

    @Test func tappingSendsTheKey() async throws {
        engine.process(report(.gl))
        #expect(output.take() == [])
        engine.process(report())
        #expect(output.take() == ["+9"])
        try await wait(400)  // no further report arrives
        #expect(output.take() == ["-9"])
        #expect(count.withLock { $0 } == 0)
    }

    @Test func otherButtonsAreNotDelayed() {
        engine.process(report(.gl, .a))
        engine.process(report(.gl))
        #expect(output.take() == ["+z", "-z"])
    }

    @Test func disconnectingCancelsTheHold() async throws {
        engine.process(report(.gl))
        engine.reset()
        try await wait(400)
        #expect(count.withLock { $0 } == 0)
        #expect(output.take() == [])
    }

    @Test func withoutShortcutTheKeyIsHeld() {
        engine.setShortcut(nil) {}
        engine.process(report(.gl))
        #expect(output.take() == ["+9"])
    }
}

@Suite struct KeyTests {
    @Test func tokensRoundTrip() {
        for code in 0..<128 {
            let key = Key(code: code)!
            #expect(Key(token: key.token) == key, "\(key.token)")
        }
        #expect(Key(code: 128) == nil)
    }

    @Test func notation() {
        #expect(Key(token: "Z") == Key(token: "z"))
        #expect(Key(token: ":") == Key(token: ";"))
        #expect(Key(token: "<f12>")?.code == 0x6F)
        #expect(Key(token: "ctrl") == nil)
        #expect(Key(token: "ฟ") == nil)
    }

    /// The codes FINAL FANTASY RESONANCE compares against (nxnative front_mac.m).
    @Test func codesMatchTheGame() {
        let expected = [
            "j": 38, "k": 40, "u": 32, "i": 34, "f": 3, "g": 5, "q": 12, "e": 14, "z": 6, "c": 8,
            "<enter>": 36, "<tab>": 48, "<left>": 123, "<up>": 126, "<right>": 124, "<down>": 125,
            "w": 13, "a": 0, "s": 1, "d": 2, "p": 35, "l": 37, ";": 41, "'": 39,
        ]
        for (token, code) in expected { #expect(Key(token: token)?.code == UInt8(code), "\(token)") }
    }

    @Test func events() throws {
        let output = SystemKeyOutput()
        let j = Key(token: "j")!, shift = Key(token: "<shift>")!
        var held = KeySet()
        held.insert(j)
        let event = try #require(output.makeEvent(j, down: true, held: held))
        #expect(event.type == .keyDown)
        #expect(event.getIntegerValueField(.keyboardEventKeycode) == 38)
        #expect(event.flags.isDisjoint(with: [.maskCommand, .maskShift, .maskControl, .maskAlternate]))

        // Independent of the active layout, Thai included
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &characters)
        #expect(String(utf16CodeUnits: characters, count: length) == "j")

        held.insert(shift)
        let shiftEvent = try #require(output.makeEvent(shift, down: true, held: held))
        #expect(shiftEvent.type == .flagsChanged)
        #expect(shiftEvent.flags.contains(.maskShift))
    }
}

@Suite struct IdleTests {
    private let engine = InputEngine(layout: Configuration.standard.defaultLayout.resolved(), output: RecordingOutput())

    @Test func onlyUseEndsTheIdleTime() {
        engine.restartIdleTime(at: 100)
        engine.process(report(), at: 110)
        engine.process(report(lx: 2060, ry: 2030), at: 120)
        #expect(engine.idleTime(at: 130) == 30, "a stick at rest wanders")
        engine.process(report(.a), at: 140)
        #expect(engine.idleTime(at: 140) == 0)
        engine.process(report(.a), at: 150)
        #expect(engine.idleTime(at: 150) == 10, "something lies on the button")
        engine.process(report(), at: 160)
        engine.process(report(lx: 2700), at: 170)
        #expect(engine.idleTime(at: 171) == 1)
    }
}
