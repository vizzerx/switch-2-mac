import Foundation
import Testing
@testable import Switch2Core

@Suite struct ControllerProtocolTests {
    // Frames quoted in the PROTOCOL.md of kennethreitz/switch2bridge-macos
    @Test func commandFrames() {
        #expect(ControllerCommand.spiRead(address: 0x1FC040, length: 0x0B)
            == hex("0291000400080000 0b7e000040c01f00"))
        #expect(ControllerCommand.playerLights(1) == hex("0991000700080000 0100000000000000"))
    }

    @Test func spiReply() throws {
        let bytes = hex("0201000410780000 0b00000040c01f00") + [UInt8](repeating: 0x11, count: 11)
        let reply = try #require(ControllerCommand.parseSPIReply(bytes))
        #expect(reply.address == 0x1FC040)
        #expect(reply.data == [UInt8](repeating: 0x11, count: 11))
        #expect(ControllerCommand.parseSPIReply([0x09] + bytes.dropFirst()) == nil)
        #expect(ControllerCommand.parseSPIReply([0x02]) == nil)
    }

    // Example requests and responses from commands.md in switch2_controller_research
    @Test func featureCommands() {
        #expect(ControllerCommand.features(.setMask, 0x2F) == hex("0c91010200040000 2f000000"))
        #expect(ControllerCommand.features(.enable, 0x2F) == hex("0c91010400040000 2f000000"))
        #expect(ControllerCommand.parseFeatureReply(hex("0c01010410780000 00000000")) == .enable)
        #expect(ControllerCommand.parseFeatureReply(hex("0901010410780000 00000000")) == nil)
    }

    @Test func power() {
        #expect(PowerInfo(reportByte: 0b0010_0100) == PowerInfo(level: 9))
        #expect(PowerInfo(reportByte: 0b0001_0111) == PowerInfo(level: 5, isPluggedIn: true, isCharging: true))
        #expect(PowerInfo(reportByte: 0b0010_1000) == nil, "level 10 does not exist")
        #expect([0, 1, 5, 9].map { PowerInfo(level: $0).percent } == [0, 10, 60, 100])
        #expect(PowerInfo(level: 1).isLow && !PowerInfo(level: 1, isPluggedIn: true).isLow && !PowerInfo(level: 2).isLow)
        #expect([0, 4, 9].map { PowerInfo(level: $0).dsuValue } == [1, 3, 5])
        #expect(PowerInfo(level: 9, isPluggedIn: true).dsuValue == 0xEF)
    }

    /// The block at 0x13040 quoted in memory_layout.md.
    @Test func gyroBias() throws {
        let bias = try #require(GyroBias(factoryBlock: hex("3BE0D341 C6606ABC 4DD7A2BB 711EDD37")))
        #expect(abs(bias.x + 0.819) < 0.001 && abs(bias.y + 0.285) < 0.001 && abs(bias.z) < 0.002)
        #expect(GyroBias(factoryBlock: [UInt8](repeating: 0xFF, count: 16)) == nil)
        #expect(GyroBias(factoryBlock: [0]) == nil)
    }

    @Test func advertisements() {
        func matches(_ data: String?, _ name: String? = nil) -> Bool {
            ControllerIdentity.matches(manufacturerData: data.map { Data(hex($0)) }, name: name)
        }
        #expect(matches("5305 01692000"), "Bluetooth SIG company ID")
        #expect(matches("7e05 01692000"), "USB vendor ID")
        #expect(matches("4c00 1005", "Pro Controller (S2)"))
        #expect(!matches("4c00 1005"))
        #expect(!matches("4c00 01692000"), "another company")
        #expect(!matches("5305 01662000"), "another Nintendo product")
        #expect(!matches(nil))
    }

    @Test func callingTheConsole() {
        func isCalling(_ data: String) -> Bool {
            ControllerIdentity.isCallingConsole(manufacturerData: Data(hex(data)))
        }
        #expect(!isCalling("5305 0100037e05692000 0100 000000000000 0f00000000000000"), "pairing")
        #expect(isCalling("5305 0100037e05692000 0100 5f1185ebf148 0f00000000000000"), "reconnecting")
        #expect(isCalling("5305 0100037e05692000 0181 5f1185ebf148 0f00000000000000"), "waking the console")
        #expect(!isCalling("5305 01692000") && !isCalling(""))
        #expect(!ControllerIdentity.isCallingConsole(manufacturerData: nil))
    }

    let documented = ControllerIdentity.inputCharacteristic
    let alternate = "7492866c-ec3e-4619-8258-32755ffcc0f8"
    let sameBlock = "7492866c-ec3e-4619-8258-32755ffcc0fa"
    let otherVendor = "ab0828b1-198e-4351-b779-901fa0e0371e"
    let battery = ControllerIdentity.fullUUID("2A19")

    @Test func inputCharacteristicChoice() {
        func choose(_ uuids: String..., pinned: String? = nil) -> ControllerIdentity.InputChoice {
            ControllerIdentity.chooseInput(notifiable: uuids, pinned: pinned)
        }
        #expect(choose(alternate, documented) == .use(documented))
        #expect(choose(documented, sameBlock, pinned: sameBlock) == .use(sameBlock))
        #expect(choose(documented, pinned: sameBlock) == .use(documented), "stale pin")
        #expect(choose(battery, otherVendor, sameBlock, alternate)
            == .probe([alternate, sameBlock, otherVendor, battery]))
        #expect(choose() == .probe([]))
    }

    @Test func probesAreCapped() {
        let many = (0..<20).map { "uuid-\($0)" }
        #expect(ControllerIdentity.chooseInput(notifiable: many, pinned: nil) == .probe(Array(many.prefix(8))))
    }
}
