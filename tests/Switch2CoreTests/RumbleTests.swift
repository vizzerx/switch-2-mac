import Foundation
import Testing
@testable import Switch2Core

@Suite struct RumbleTests {
    private func parse(_ line: String) -> Rumble? { Rumble(line: Data(line.utf8)) }

    @Test func readsTheLinesOfTheDriver() {
        let line = #"{"durationMilliseconds":100,"intensities":{"highFrequency":0,"leftHaptic":65535,"leftTrigger":13107,"lowFrequency":65535,"rightHaptic":0,"rightTrigger":0},"type":"SetRumble"}"#
        // Named by `recordKey` in the driver, not by the raw values of its motors
        #expect(parse(line) == Rumble(low: 1, high: 0.2, duration: 0.1 + Rumble.grace))
        #expect(parse(#"{"type":"SetRumble","intensities":{"lowFrequency":0,"highFrequency":65535}}"#) == Rumble(low: 0, high: 1))
        #expect(parse(#"{"type":"StopRumble"}"#) == .off)
        #expect(parse(#"{"type":"SetLight"}"#) == nil && parse("Publishing") == nil && parse("") == nil)
    }

    @Test func reportsAreThoseOfSDL() throws {
        var signal = RumbleSignal()
        signal.play(Rumble(low: 1, high: 1), scale: 1, at: 0)
        let first = signal.next(at: 0, over: .usb), second = signal.next(at: 0, over: .bluetooth)
        let usb = try #require(first)
        // 29000 at 0x187 and 0x112, calculated with EncodeHDRumble
        let actuator: [UInt8] = [0x50, 0x87, 0x15, 0x27, 0x51, 0x71]
        #expect(usb.count == 64 && usb[0] == 0x02)
        #expect(Array(usb[1..<7]) == actuator && Array(usb[17..<23]) == actuator)
        #expect(usb[7..<17].allSatisfy { $0 == 0 } && usb[23...].allSatisfy { $0 == 0 })
        let bluetooth = try #require(second)
        #expect(bluetooth.count == 42 && bluetooth[0] == 0 && bluetooth[1] == 0x51)
        #expect(bluetooth[2..<7] == usb[2..<7])
    }

    @Test func endsByItself() {
        var signal = RumbleSignal()
        /// The high byte of the heavy motor's strength, or nil at rest.
        func low(at now: Double) -> UInt8? { signal.next(at: now, over: .usb)?[6] }
        #expect(low(at: 0) == nil)
        signal.play(.off, scale: 1, at: 0)
        #expect(signal.isOver)
        signal.play(Rumble(low: 1, high: 0, duration: 0.5), scale: 1, at: 10)
        #expect(low(at: 10.4) != 0)
        for _ in 0..<3 { #expect(low(at: 10.5) == 0) }
        #expect(low(at: 10.5) == nil && signal.isOver)
        // Without a duration it lasts until the next command, but not for ever
        signal.play(Rumble(low: 1, high: 0), scale: 1, at: 20)
        #expect(low(at: 49) != 0)
        #expect(low(at: 20 + RumbleSignal.longest) == 0)
        // Turned off in the settings
        signal = RumbleSignal()
        signal.play(Rumble(low: 1, high: 1), scale: RumbleStrength.off.scale, at: 0)
        #expect(low(at: 0) == nil)
    }
}
