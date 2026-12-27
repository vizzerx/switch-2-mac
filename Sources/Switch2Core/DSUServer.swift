import Darwin
import Foundation
import os

/// Cemuhook (DSU) server: exposes the controller over UDP so emulators such as
/// Dolphin, Cemu and Ryujinx can read the sticks as analog input, and motion.
///
/// Protocol reference: https://github.com/v1993/cemuhook-protocol
public final class DSUServer: Sendable {
    public struct StartError: LocalizedError {
        public let errorDescription: String?
    }

    enum Message: UInt32 {
        case version = 0x100000, ports = 0x100001, data = 0x100002
    }

    static let protocolVersion: UInt16 = 1001
    static let serverID: UInt32 = 0x5332_4D43  // "S2MC"
    /// Locally administered, made-up address so clients can identify the pad.
    static let padAddress: [UInt8] = [0x02] + Array("S2MAC".utf8)
    /// Clients must repeat their data request at least this often.
    static let clientTimeout: TimeInterval = 5
    static let dataPacketLength = 100

    private struct Client: Hashable {
        var address: in_addr_t
        var port: in_port_t
    }

    private struct State {
        var socket: Int32 = -1
        var port: UInt16 = 0
        var source: (any DispatchSourceRead)?
        var closed: DispatchSemaphore?
        var isConnected = false
        var power: PowerInfo?
        var counter: UInt32 = 0
        /// Last request time, in `now` seconds.
        var clients: [Client: TimeInterval] = [:]
    }

    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private let queue = DispatchQueue(label: "dsu-server", qos: .userInteractive)

    public init() {}

    deinit { stop() }

    // MARK: Lifecycle

    /// The port in use, or nil when stopped.
    public var port: UInt16? { state.withLockUnchecked { $0.socket >= 0 ? $0.port : nil } }

    /// Starts listening, replacing a previous socket. Port 0 picks a free port.
    public func start(host: String, port: UInt16) throws {
        stop()
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host == "localhost" ? "127.0.0.1" : host, &address.sin_addr) == 1 else {
            throw StartError(errorDescription: tr("“\(host)” is not an IPv4 address."))
        }
        let descriptor = socket(AF_INET, SOCK_DGRAM, 0)
        // No SO_REUSEADDR: UDP has no TIME_WAIT to work around, and a second
        // server must fail loudly instead of sharing the port.
        guard descriptor >= 0, fcntl(descriptor, F_SETFL, O_NONBLOCK) >= 0,
              withSocketAddress(&address, { bind(descriptor, $0, $1) }) == 0
        else {
            let reason = String(cString: strerror(errno))
            if descriptor >= 0 { close(descriptor) }
            throw StartError(errorDescription: tr("Could not listen on \(host), port \(String(port)): \(reason)."))
        }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        }

        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        let closed = DispatchSemaphore(value: 0)
        source.setEventHandler { [weak self] in self?.receive(from: descriptor) }
        source.setCancelHandler {
            close(descriptor)
            closed.signal()
        }
        state.withLockUnchecked {
            $0.socket = descriptor
            $0.port = UInt16(bigEndian: address.sin_port)
            $0.source = source
            $0.closed = closed
        }
        source.resume()
    }

    /// Returns once the port is free again.
    public func stop() {
        let (source, closed) = state.withLockUnchecked { state in
            defer {
                state.socket = -1
                state.source = nil
                state.closed = nil
                state.clients = [:]
            }
            return (state.source, state.closed)
        }
        source?.cancel()
        closed?.wait()
    }

    public func setConnected(_ connected: Bool) {
        state.withLockUnchecked { $0.isConnected = connected }
    }

    public func setPower(_ power: PowerInfo?) {
        state.withLockUnchecked { $0.power = power }
    }

    public var clientCount: Int {
        let oldest = Self.now - Self.clientTimeout
        return state.withLockUnchecked { $0.clients.values.count { $0 >= oldest } }
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    // MARK: Sending

    /// Streams one input state to every client seen recently.
    /// `motionTime` is when `motion` arrived, in seconds of system uptime.
    public func push(
        _ buttons: InputMask, _ axes: StickAxes, motion: Motion? = nil, motionTime: TimeInterval? = nil
    ) {
        state.withLockUnchecked { state in
            guard state.socket >= 0, !state.clients.isEmpty else { return }
            let now = Self.now
            for (client, seen) in state.clients where now - seen > Self.clientTimeout {
                state.clients[client] = nil
            }
            guard !state.clients.isEmpty else { return }
            state.counter &+= 1
            let packet = Self.dataPacket(
                buttons, axes, motion, isConnected: state.isConnected, power: state.power,
                counter: state.counter, microseconds: UInt64((motionTime ?? now) * 1_000_000)
            )
            for client in state.clients.keys { Self.send(packet, to: client, from: state.socket) }
        }
    }

    private static func send(_ packet: [UInt8], to client: Client, from descriptor: Int32) {
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_port = client.port
        address.sin_addr.s_addr = client.address
        // Best effort, as UDP is: a lost packet is replaced by the next report
        _ = withSocketAddress(&address) { sendto(descriptor, packet, packet.count, 0, $0, $1) }
    }

    // MARK: Receiving

    private func receive(from descriptor: Int32) {
        var buffer = [UInt8](repeating: 0, count: 1024)
        while true {
            var address = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(descriptor, &buffer, buffer.count, 0, $0, &length)
                }
            }
            guard count >= 0 else { return }
            let client = Client(address: address.sin_addr.s_addr, port: address.sin_port)
            state.withLockUnchecked { state in
                // The server may have been stopped since the packet arrived
                guard state.socket == descriptor else { return }
                for reply in Self.handle(Array(buffer[..<count]), from: client, &state) {
                    Self.send(reply, to: client, from: descriptor)
                }
            }
        }
    }

    private static func handle(_ request: [UInt8], from client: Client, _ state: inout State) -> [[UInt8]] {
        guard request.count >= 20, request.starts(with: Array("DSUC".utf8)) else { return [] }
        func int(at offset: Int) -> UInt32 {
            (0..<4).reduce(0) { $0 | UInt32(request[offset + $1]) << UInt32(8 * $1) }
        }
        switch Message(rawValue: int(at: 16)) {
        case .version:
            return [packet(.version, payload: bytes(protocolVersion) + [0, 0])]
        case .ports:
            guard request.count >= 24 else { return [] }
            let count = max(0, min(4, Int(Int32(bitPattern: int(at: 20)))))
            return request[24...].prefix(count).map {
                packet(.ports, payload: portInfo(slot: $0, isConnected: state.isConnected, power: state.power) + [0])
            }
        case .data:
            state.clients[client] = now
            return []
        case nil:
            return []
        }
    }

    // MARK: Packets

    private static func bytes<T: FixedWidthInteger>(_ value: T) -> [UInt8] {
        withUnsafeBytes(of: value.littleEndian, Array.init)
    }

    private static func packet(_ message: Message, payload: [UInt8]) -> [UInt8] {
        var packet: [UInt8] = []
        packet.reserveCapacity(20 + payload.count)
        packet += "DSUS".utf8
        packet += bytes(protocolVersion)
        packet += bytes(UInt16(4 + payload.count))
        packet += [0, 0, 0, 0]  // checksum, filled in below
        packet += bytes(serverID)
        packet += bytes(message.rawValue)
        packet += payload
        packet.replaceSubrange(8..<12, with: bytes(CRC32.checksum(packet)))
        return packet
    }

    private static func portInfo(slot: UInt8, isConnected: Bool, power: PowerInfo?) -> [UInt8] {
        guard slot == 0 else { return [slot] + Array(repeating: 0, count: 10) }
        // State, full gyro model, Bluetooth, address, battery (0 is unknown)
        return [0, isConnected ? 2 : 0, 2, 2] + padAddress + [isConnected ? power?.dsuValue ?? 0 : 0]
    }

    // Buttons map by position from the Switch layout: A→Circle, B→Cross,
    // X→Triangle, Y→Square, −→Share, +→Options, Home→PS, Capture→Touch.
    // GL, GR and C have no DSU equivalent. Lowest bit first.
    private static let buttons1 = mask([.minus, .leftStick, .rightStick, .plus, .up, .right, .down, .left])
    private static let buttons2 = mask([.zl, .zr, .l, .r, .x, .a, .b, .y])
    private static let analogOrder = mask([.left, .down, .right, .up, .y, .b, .a, .x, .r, .l, .zr, .zl])

    private static func mask(_ buttons: [PadButton]) -> [UInt32] {
        buttons.map { 1 << UInt32(PadInput.button($0).index) }
    }

    private static func dataPacket(
        _ buttons: InputMask, _ axes: StickAxes, _ motion: Motion?,
        isConnected: Bool, power: PowerInfo?, counter: UInt32, microseconds: UInt64
    ) -> [UInt8] {
        func packed(_ masks: [UInt32]) -> UInt8 {
            var result: UInt8 = 0
            for (bit, mask) in masks.enumerated() where buttons.bits & mask != 0 { result |= 1 << UInt8(bit) }
            return result
        }
        func full(_ on: Bool) -> UInt8 { on ? 0xFF : 0 }

        var payload = portInfo(slot: 0, isConnected: isConnected, power: power)
        payload.reserveCapacity(dataPacketLength)
        payload.append(1)  // connected
        payload += bytes(counter)
        payload += [
            packed(buttons1), packed(buttons2),
            full(buttons.contains(.button(.home))), full(buttons.contains(.button(.capture))),
            axisByte(axes.leftX), axisByte(axes.leftY), axisByte(axes.rightX), axisByte(axes.rightY),
        ]
        for mask in analogOrder { payload.append(full(buttons.bits & mask != 0)) }
        payload += repeatElement(0, count: 12)  // two inactive touches
        payload += bytes(microseconds)
        if let motion {
            for value in [
                motion.accelerationX, motion.accelerationY, motion.accelerationZ,
                motion.pitch, motion.yaw, motion.roll,
            ] { payload += bytes(value.bitPattern) }
        } else {
            payload += repeatElement(0, count: 24)
        }
        return packet(.data, payload: payload)
    }

    /// -1...1 to 0...255 with 128 at the centre.
    private static func axisByte(_ value: Float) -> UInt8 {
        UInt8(max(0, min(255, ((value + 1) * 127.5).rounded(.toNearestOrEven))))
    }
}

private func withSocketAddress<R>(
    _ address: inout sockaddr_in, _ body: (UnsafePointer<sockaddr>, socklen_t) -> R
) -> R {
    withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            body($0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { crc, _ in crc & 1 != 0 ? 0xEDB8_8320 ^ (crc >> 1) : crc >> 1 }
    }

    static func checksum(_ bytes: [UInt8]) -> UInt32 {
        ~bytes.reduce(~0) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }
}
