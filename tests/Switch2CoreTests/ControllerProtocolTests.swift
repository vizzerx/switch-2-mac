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
