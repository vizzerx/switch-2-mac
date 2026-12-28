import Foundation

/// Command frames for the controller's command characteristic.
///
/// Frame format, SPI read, player lights and factory calibration addresses are
/// adapted from https://github.com/kennethreitz/switch2bridge-macos (MIT), itself
/// based on https://github.com/darthcloud/BlueRetro/issues/1249. The addresses
/// match SDL's SDL_hidapi_switch2.c.
public enum ControllerCommand {
    public static let stickBlockLength = 9
    public static let leftStickAddress: UInt32 = 0x130A8
    public static let rightStickAddress: UInt32 = 0x130E8

    public static let gyroBiasAddress: UInt32 = 0x13040
    public static let gyroBlockLength = 16

    static let frameLength = 16

    public static func spiRead(address: UInt32, length: UInt8) -> [UInt8] {
        frame(report: 0x02, command: 0x04,
              payload: [length, 0x7E, 0, 0] + withUnsafeBytes(of: address.littleEndian, Array.init))
    }

    /// One bit per LED.
    public static func playerLights(_ pattern: UInt8) -> [UInt8] {
        frame(report: 0x09, command: 0x07, payload: [pattern & 0x0F])
    }

    public enum FeatureAction: UInt8, Sendable {
        /// Features outside the mask cannot be switched.
        case setMask = 0x02
        case enable = 0x04, disable = 0x05
    }

    public static let motionFeature: UInt8 = 0x04
    /// Buttons, sticks and rumble. Only a cable needs this for rumble.
    public static let rumbleFeatures: UInt8 = 0x23
    /// Buttons, sticks, motion and rumble: the set the console asks for.
    public static let consoleFeatures: UInt8 = 0x2F

    /// Prepares the actuators, as the console and SDL do. What the values mean is not known.
    public static func rumbleSetup(byCable: Bool) -> [UInt8] {
        [0x0A, 0x91, byCable ? 0 : 1, 0x08, 0, 0x14, 0, 0, 0x01] + [UInt8](repeating: 0xFF, count: 8)
            + [0x35, 0x00, 0x46] + [UInt8](repeating: 0, count: 8)
    }

    /// Feature select, byte for byte as the console sends it over Bluetooth.
    public static func features(_ action: FeatureAction, _ flags: UInt8, byCable: Bool = false) -> [UInt8] {
        [0x0C, 0x91, byCable ? 0 : 1, action.rawValue, 0, 0x04, 0, 0, flags, 0, 0, 0]
    }

    /// The action a feature select reply answers, or nil for any other reply.
    public static func parseFeatureReply(_ reply: [UInt8]) -> FeatureAction? {
        guard reply.count >= 8, reply[0] == 0x0C else { return nil }
        return FeatureAction(rawValue: reply[3])
    }

    /// Address and data of an SPI read reply, or nil for any other reply.
    ///
    /// The result byte differs between transports and firmwares (0xF8 or 0x78),
    /// so callers match replies on the echoed address.
    public static func parseSPIReply(_ reply: [UInt8]) -> (address: UInt32, data: [UInt8])? {
        guard reply.count >= frameLength, reply[0] == 0x02, reply[3] == 0x04 else { return nil }
        let address = (0..<4).reduce(UInt32(0)) { $0 | UInt32(reply[12 + $1]) << UInt32(8 * $1) }
        return (address, Array(reply.dropFirst(frameLength).prefix(Int(reply[8]))))
    }

    private static func frame(report: UInt8, command: UInt8, payload: [UInt8]) -> [UInt8] {
        let bytes = [report, 0x91, 0, command, 0, 0x08, 0, 0] + payload
        return bytes + Array(repeating: 0, count: frameLength - bytes.count)
    }
}

/// What the bridge knows about the controller's Bluetooth side.
public enum ControllerIdentity {
    /// 0x0553 is Nintendo's Bluetooth SIG ID, 0x057E its USB vendor ID. Both
    /// have been seen in advertisements, depending on firmware.
    static let companyIDs: Set<UInt16> = [0x0553, 0x057E]
    /// Product ID 0x2069 as it appears on the wire.
    static let productID = Data([0x69, 0x20])

    public static let inputCharacteristic = "7492866c-ec3e-4619-8258-32755ffcc0f9"
    /// Streams input on controllers without the one above (issue #15).
    /// Probed rather than trusted.
    static let alternateInputCharacteristic = "7492866c-ec3e-4619-8258-32755ffcc0f8"
    /// Input report 0x05, the only one with motion data in a documented format.
    /// The controller streams one input report at a time, so this replaces the
    /// characteristic above while motion is on.
    public static let motionCharacteristic = "ab7de9be-89fe-49ad-828f-118f09df7fd2"
    public static let commandCharacteristic = "649d4ac9-8eb7-4e6c-af44-1ea54fe5f005"
    public static let responseCharacteristic = "c765a961-d9d8-4d36-a20a-5315b111836a"

    /// Takes the rumble of the Pro Controller.
    public static let rumbleCharacteristic = "cc483f51-9258-427d-a939-630c31f72b05"

    static let vendorPrefix = "7492866c"
    static let bluetoothBaseSuffix = "-0000-1000-8000-00805f9b34fb"
    static let maximumProbes = 8

    /// Whether byte 1 of this characteristic's reports is the battery state.
    public static func reportsPower(_ characteristic: String) -> Bool {
        characteristic == inputCharacteristic || characteristic == alternateInputCharacteristic
    }

    /// `manufacturerData` is CoreBluetooth's form: little-endian company ID, then payload.
    public static func matches(manufacturerData: Data?, name: String?) -> Bool {
        if let data = manufacturerData, data.count > 2 {
            let company = UInt16(data[data.startIndex]) | UInt16(data[data.startIndex + 1]) << 8
            if companyIDs.contains(company), data.dropFirst(2).range(of: productID) != nil {
                return true
            }
        }
        // Some macOS versions expose the name without manufacturer data
        return name?.contains("Pro Controller") ?? false
    }

    /// Whether the controller is calling the console it is paired with, which
    /// it does after any button press. It then ignores everybody else; only the
    /// SYNC button makes it answer a Mac.
    ///
    /// The advertisement has the console's address at offset 12, and zeros
    /// there in pairing mode. Source: bluetooth_interface.md in
    /// ndeadly/switch2_controller_research.
    public static func isCallingConsole(manufacturerData: Data?) -> Bool {
        guard let data = manufacturerData.map(Array.init), data.count >= 18,
              data[0] == 0x53, data[1] == 0x05
        else { return false }
        return data[12..<18].contains { $0 != 0 }
    }

    public enum InputChoice: Equatable, Sendable {
        case use(String)
        case probe([String])
    }

    /// Picks the characteristic that streams input: the pinned one, else the
    /// documented one, else a list to probe, likeliest first.
    /// `notifiable` holds lowercase 128-bit UUIDs in discovery order.
    public static func chooseInput(notifiable: [String], pinned: String?) -> InputChoice {
        if let pinned, notifiable.contains(pinned) { return .use(pinned) }
        if notifiable.contains(inputCharacteristic) { return .use(inputCharacteristic) }

        func rank(_ uuid: String) -> Int {
            if uuid == alternateInputCharacteristic { return 0 }
            if uuid.hasSuffix(bluetoothBaseSuffix) { return 3 }  // battery level and the like
            return uuid.hasPrefix(vendorPrefix) ? 1 : 2
        }
        let ordered = (0...3).flatMap { wanted in notifiable.filter { rank($0) == wanted } }
        return .probe(Array(ordered.prefix(maximumProbes)))
    }

    /// Lowercase 128-bit form of a CoreBluetooth UUID string, which may be short.
    public static func fullUUID(_ uuid: String) -> String {
        let lower = uuid.lowercased()
        switch lower.count {
        case 4: return "0000" + lower + bluetoothBaseSuffix
        case 8: return lower + bluetoothBaseSuffix
        default: return lower
        }
    }
}
