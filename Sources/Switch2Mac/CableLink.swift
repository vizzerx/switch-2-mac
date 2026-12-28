import Foundation
import IOKit.hid
import IOUSBHost
import Switch2Core

/// The controller on a USB cable.
///
/// It stays silent until it gets one command. From then on it is an ordinary
/// gamepad to macOS, and this reads along for the input test, DSU and keys.
final class CableLink: @unchecked Sendable {
    enum Event: Sendable {
        case plugged(name: String)
        case started(isCalibrated: Bool)
        case failed(String)
        case power(PowerInfo)
        case unplugged
    }

    private let engine: InputEngine
    private let onEvent: @Sendable (Event) -> Void
    /// Reports arrive here. Commands wait for replies, so they have their own.
    private let queue = DispatchQueue(label: "cable-link", qos: .userInteractive)
    private let commands = DispatchQueue(label: "cable-commands", qos: .userInitiated)
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

    // Confined to `queue`
    private var device: IOHIDDevice?
    private var isReading = false
    private var power: PowerInfo?

    private static let attempts = 4

    init(engine: InputEngine, onEvent: @escaping @Sendable (Event) -> Void) {
        self.engine = engine
        self.onEvent = onEvent
    }

    /// Looks out for the cable for as long as the app runs.
    func watch() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey: USBController.vendorID, kIOHIDProductIDKey: USBController.productID,
            kIOHIDTransportKey: "USB",
        ] as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            CableLink.from(context).plugged(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            CableLink.from(context).unplugged(device)
        }, context)
        IOHIDManagerRegisterInputReportCallback(manager, { context, _, sender, _, _, bytes, count in
            CableLink.from(context).read(UnsafeRawBufferPointer(start: bytes, count: count))
        }, context)
        IOHIDManagerSetDispatchQueue(manager, queue)
        let status = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if status != kIOReturnSuccess { Log.error("Cable: cannot read gamepads (\(Self.hex(status)))") }
        IOHIDManagerActivate(manager)
    }

    private static func from(_ context: UnsafeMutableRawPointer?) -> CableLink {
        Unmanaged<CableLink>.fromOpaque(context!).takeUnretainedValue()
    }

    private static func hex(_ status: IOReturn) -> String { "0x" + String(UInt32(bitPattern: status), radix: 16) }

    // MARK: Device

    private func plugged(_ new: IOHIDDevice) {
        guard device == nil else { return }
        device = new
        let name = IOHIDDeviceGetProperty(new, kIOHIDProductKey as CFString) as? String ?? "Switch 2 Pro Controller"
        Log.info("Cable: \(name) plugged in")
        onEvent(.plugged(name: name))
    }

    private func unplugged(_ old: IOHIDDevice) {
        guard device === old else { return }
        device = nil
        isReading = false
        power = nil
        engine.reset()
        Log.info("Cable: unplugged")
        onEvent(.unplugged)
    }

    private func read(_ report: UnsafeRawBufferPointer) {
        guard isReading, report.first == USBController.reportID, report.count > InputReport.minimumLength else { return }
        let input = UnsafeRawBufferPointer(rebasing: report.dropFirst())
        engine.process(input)
        guard let new = PowerInfo(reportByte: input[1]), new != power else { return }
        power = new
        onEvent(.power(new))
    }

    // MARK: Commands

    /// Turns the input on. Called once nothing else feeds the engine.
    func start() {
        commands.async { [self] in
            var failure = ""
            for attempt in 0..<Self.attempts {
                // The interfaces appear a moment after the device
                if attempt > 0 { Thread.sleep(forTimeInterval: 0.5) }
                do {
                    let calibration = try Self.wakeUp()
                    return queue.async { [self] in
                        guard device != nil else { return }
                        if let calibration { engine.setCalibration(calibration) }
                        isReading = true
                        Log.info("Cable: started, \(calibration == nil ? "nominal" : "factory") stick range")
                        onEvent(.started(isCalibrated: calibration != nil))
                    }
                } catch {
                    failure = error.localizedDescription
                    Log.info("Cable: attempt \(attempt + 1) failed: \(error)")
                }
            }
            queue.async { [self, failure] in
                if device != nil { onEvent(.failed(failure)) }
            }
        }
    }

    /// Returns the stick calibration, or nil when it could not be read.
    private static func wakeUp() throws -> StickCalibration? {
        let matching = IOServiceMatching("IOUSBHostInterface") as NSMutableDictionary
        matching["IOPropertyMatch"] = [
            "idVendor": USBController.vendorID, "idProduct": USBController.productID,
            "bInterfaceNumber": USBController.commandInterface,
        ]
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { throw CableError.noInterface }
        defer { IOObjectRelease(service) }
        let interface = try IOUSBHostInterface(__ioService: service, options: [], queue: nil, interestHandler: nil)
        // Given back at once: a game may want to send commands of its own
        defer { interface.destroy() }

        let (output, input) = try bulkPipes(of: interface)
        func send(_ command: [UInt8]) throws -> [UInt8] {
            var count = 0
            let data = NSMutableData(bytes: command, length: command.count)
            try output.__sendIORequest(with: data, bytesTransferred: &count, completionTimeout: 1)
            let reply = NSMutableData(length: 256)!
            try input.__sendIORequest(with: reply, bytesTransferred: &count, completionTimeout: 1)
            return Array((reply as Data).prefix(count))
        }

        _ = try send(USBController.start)
        // Best effort from here: the controller works without the rest
        _ = try? send(ControllerCommand.playerLights(1))
        func stick(_ address: UInt32) -> StickCalibration.Stick? {
            let command = ControllerCommand.spiRead(address: address, length: UInt8(ControllerCommand.stickBlockLength))
            guard let bytes = try? send(command), let reply = ControllerCommand.parseSPIReply(bytes),
                  reply.address == address
            else { return nil }
            return StickCalibration.Stick(factoryBlock: reply.data)
        }
        var calibration = StickCalibration()
        guard let left = stick(ControllerCommand.leftStickAddress),
              let right = stick(ControllerCommand.rightStickAddress)
        else { return nil }
        calibration.left = left
        calibration.right = right
        return calibration
    }

    private static func bulkPipes(of interface: IOUSBHostInterface) throws -> (output: IOUSBHostPipe, input: IOUSBHostPipe) {
        let configuration = interface.configurationDescriptor
        let bytes = UnsafeRawBufferPointer(
            start: UnsafeRawPointer(configuration), count: Int(UInt16(littleEndian: configuration.pointee.wTotalLength))
        )
        var output: Int?, input: Int?
        var offset = 0, isWanted = false
        while offset + 4 <= bytes.count, bytes[offset] >= 2 {
            switch bytes[offset + 1] {
            case 0x04: isWanted = bytes[offset + 2] == UInt8(USBController.commandInterface)
            case 0x05 where isWanted && bytes[offset + 3] & 0x03 == 0x02:
                let address = Int(bytes[offset + 2])
                if address & 0x80 != 0 { input = address } else { output = address }
            default: break
            }
            offset += Int(bytes[offset])
        }
        guard let output, let input else { throw CableError.noInterface }
        return (try interface.copyPipe(withAddress: output), try interface.copyPipe(withAddress: input))
    }
}

private enum CableError: LocalizedError {
    case noInterface

    var errorDescription: String? { tr("The controller did not offer its USB commands.") }
}
