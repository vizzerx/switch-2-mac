import Testing
@testable import Switch2Core

@Suite struct USBControllerTests {
    /// Recorded from a Pro Controller on a cable, at rest.
    private static let report: [UInt8] = [0x09, 0x00, 0x23, 0, 0, 0, 0xF4, 0xB7, 0x8D, 0x97, 0xE8, 0x7D, 0x30]

    @Test func reportMatchesBluetoothAfterItsID() throws {
        let bytes = Array(Self.report.dropFirst())
        let input = try #require(InputReport(bytes))
        #expect(input.buttons == InputMask())
        for value in [input.leftX, input.leftY, input.rightX, input.rightY] { #expect((1700...2400).contains(value)) }
        #expect(PowerInfo(reportByte: bytes[1]) == PowerInfo(level: 8, isPluggedIn: true, isCharging: true))
    }

    @Test func startLeavesThePairingAlone() {
        #expect(USBController.start[0] == 0x03 && USBController.start[3] == 0x0D)
        #expect(USBController.start.count == 8 + Int(USBController.start[5]))
        let select = USBController.selectReport
        #expect(select[0] == 0x03 && select[3] == 0x0A && select[8] == 0x09 && select.count == 8 + Int(select[5]))
    }

    @Test func mappingUsesTheButtonOrderOfTheReport() {
        func bit(_ button: PadButton) -> String { "b\(PadInput.button(button).index)" }
        let lines = USBController.sdlMapping.split(separator: "\n")
        #expect(lines.count == 2)
        for line in lines {
            for (name, button) in [("back", PadButton.minus), ("start", .plus), ("guide", .home), ("leftshoulder", .l),
                                   ("righttrigger", .zr), ("leftstick", .leftStick), ("dpup", .up), ("dpleft", .left)] {
                #expect(line.contains(",\(name):\(bit(button)),"))
            }
        }
        #expect(lines[0].contains(",a:\(bit(.a)),b:\(bit(.b)),") && lines[1].contains(",a:\(bit(.b)),b:\(bit(.a)),"))
    }
}
