import Darwin
import Foundation
import Testing
@testable import Switch2Core

/// A UDP client on localhost.
private final class Client {
    let descriptor = socket(AF_INET, SOCK_DGRAM, 0)
    var server = sockaddr_in()

    init(port: UInt16) {
        var timeout = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        server.sin_family = sa_family_t(AF_INET)
        server.sin_port = port.bigEndian
        server.sin_addr.s_addr = inet_addr("127.0.0.1")
    }

    deinit { close(descriptor) }

    func send(_ bytes: [UInt8]) {
        _ = withUnsafePointer(to: &server) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(descriptor, bytes, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
    }

    func request(_ type: UInt32, _ payload: [UInt8] = []) {
        send(Array("DSUC".utf8) + [0xE9, 3, UInt8(4 + payload.count), 0] + [UInt8](repeating: 0, count: 8)
            + withUnsafeBytes(of: type.littleEndian, Array.init) + payload)
    }

    func receive() -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: 1024)
        let count = recv(descriptor, &buffer, buffer.count, 0)
        return count >= 0 ? Array(buffer[..<count]) : nil
    }
}

private func integer(_ packet: [UInt8], _ offset: Int, bytes: Int) -> UInt64 {
    (0..<bytes).reduce(0) { $0 | UInt64(packet[offset + $1]) << UInt64(8 * $1) }
}

private func hasValidHeader(_ packet: [UInt8], type: UInt32) -> Bool {
    var blank = packet
    blank.replaceSubrange(8..<12, with: [0, 0, 0, 0])
    return packet.starts(with: Array("DSUS".utf8))
        && integer(packet, 6, bytes: 2) == packet.count - 16
        && integer(packet, 8, bytes: 4) == CRC32.checksum(blank)
        && integer(packet, 16, bytes: 4) == type
}

@Suite struct DSUServerTests {
    private let server = DSUServer()
    private let client: Client

    init() throws {
        try server.start(host: "127.0.0.1", port: 0)
        client = Client(port: server.port!)
    }

    private func subscribe() async throws {
        client.request(0x100002, [UInt8](repeating: 0, count: 8))
        for _ in 0..<100 where server.clientCount == 0 { try await Task.sleep(for: .milliseconds(5)) }
        try #require(server.clientCount == 1)
    }

    @Test func checksum() {
        #expect(CRC32.checksum(Array("123456789".utf8)) == 0xCBF4_3926)
    }

    @Test func portConflictIsReported() {
        let other = DSUServer()
        #expect(throws: DSUServer.StartError.self) { try other.start(host: "127.0.0.1", port: server.port!) }
        #expect(other.port == nil)
    }

    @Test func portIsFreeAfterStop() throws {
        let port = server.port!
        server.stop()
        server.push(InputMask(), StickAxes())
        #expect(server.port == nil)
        try server.start(host: "localhost", port: port)
    }

    @Test func version() throws {
        client.request(0x100000)
        let reply = try #require(client.receive())
        #expect(hasValidHeader(reply, type: 0x100000))
        #expect(integer(reply, 20, bytes: 2) == 1001)
    }

    @Test func ports() throws {
        client.request(0x100001, [2, 0, 0, 0, 0, 1])
        let first = try #require(client.receive()), second = try #require(client.receive())
        #expect(hasValidHeader(first, type: 0x100001) && first.count == 32)
        #expect(first[20...22] == [0, 0, 2])
        #expect(Array(first[24..<30]) == DSUServer.padAddress)
        #expect(second[20] == 1 && second[21..<31].allSatisfy { $0 == 0 })

        server.setConnected(true)
        client.request(0x100001, [1, 0, 0, 0, 0])
        #expect(try #require(client.receive())[21] == 2)
    }

    @Test func data() async throws {
        server.setConnected(true)
        try await subscribe()
        let buttons = InputMask(.button(.a), .button(.zl), .button(.up), .button(.minus), .button(.home))
        server.push(buttons, StickAxes(leftX: 0.5, leftY: -1, rightX: 0, rightY: 1))
        let packet = try #require(client.receive())
        #expect(hasValidHeader(packet, type: 0x100002) && packet.count == 100)
        #expect(packet[21] == 2 && packet[31] == 1)
        #expect(packet[36...39] == [0x11, 0x21, 0xFF, 0])
        #expect(packet[40...43] == [191, 0, 128, 255])
        #expect(packet[44..<56].enumerated().filter { $0.element == 0xFF }.map(\.offset) == [3, 6, 11])
        #expect(integer(packet, 68, bytes: 8) > 0)
        #expect(packet[76...].allSatisfy { $0 == 0 })

        server.push(buttons, StickAxes())
        let next = try #require(client.receive())
        #expect(integer(next, 32, bytes: 4) == integer(packet, 32, bytes: 4) + 1)
    }

    private func float(_ packet: [UInt8], _ offset: Int) -> Float {
        Float(bitPattern: UInt32(integer(packet, offset, bytes: 4)))
    }

    @Test func motionAndBattery() async throws {
        server.setConnected(true)
        server.setPower(PowerInfo(level: 9))
        try await subscribe()
        let engine = InputEngine(
            layout: Configuration.standard.defaultLayout.resolved(), output: RecordingOutput(), dsu: server
        )
        // Lying flat, turning: z carries gravity
        #expect(engine.processMotion(motionReport(acceleration: (0, 0, 4096), rotation: (16384, 0, 8192))))
        let packet = try #require(client.receive())
        #expect(hasValidHeader(packet, type: 0x100002) && packet.count == 100)
        #expect(packet[30] == 5)
        #expect(abs(float(packet, 80) + 1) < 0.001, "DSU has -1 g on y when the pad lies flat")
        #expect(abs(float(packet, 88) - 1000) < 1 && abs(float(packet, 92) + 500) < 1 && float(packet, 96) == 0)

        // Input reports in between repeat the sample with its own time
        engine.process(report(.a))
        let repeated = try #require(client.receive())
        #expect(repeated[37] == 0x20 && repeated[68...] == packet[68...])
        engine.clearMotion()
        engine.process(report())
        #expect(try #require(client.receive())[76...].allSatisfy { $0 == 0 })
    }

    @Test func motionReportsHaveTheInputToo() {
        let output = RecordingOutput()
        let engine = InputEngine(layout: Configuration.standard.defaultLayout.resolved(), output: output)
        // Every button by its place in report 0x05
        let places: [(PadButton, Int, UInt8)] = [
            (.y, 4, 0x01), (.x, 4, 0x02), (.b, 4, 0x04), (.a, 4, 0x08), (.r, 4, 0x40), (.zr, 4, 0x80),
            (.minus, 5, 0x01), (.plus, 5, 0x02), (.rightStick, 5, 0x04), (.leftStick, 5, 0x08),
            (.home, 5, 0x10), (.capture, 5, 0x20), (.c, 5, 0x40),
            (.down, 6, 0x01), (.up, 6, 0x02), (.right, 6, 0x04), (.left, 6, 0x08), (.l, 6, 0x40), (.zl, 6, 0x80),
            (.gr, 7, 0x01), (.gl, 7, 0x02),
        ]
        #expect(Set(places.map(\.0)) == Set(PadButton.allCases))
        for (button, byte, bit) in places {
            var bytes = motionReport(acceleration: (0, 0, 4096), rotation: (0, 0, 0))
            bytes[byte] = bit
            engine.processMotion(bytes)
            #expect(engine.snapshot.active == InputMask(.button(button)))
        }
        engine.processMotion(motionReport(acceleration: (0, 0, 4096), rotation: (0, 0, 0)))
        #expect(engine.snapshot.active == InputMask() && !output.take().isEmpty)

        var tilted = motionReport(acceleration: (0, 0, 4096), rotation: (0, 0, 0))
        (tilted[10], tilted[11]) = (0xFF, 0x0F)
        engine.processMotion(tilted)
        #expect(engine.snapshot.axes.leftX > 0.9 && engine.snapshot.axes.rightX == 0)
    }

    @Test func driftIsRemovedAtRest() {
        func motion(_ pitch: Float, _ yaw: Float, _ x: Float = 0) -> Motion {
            var motion = motionReport(acceleration: (0, 0, 4096), rotation: (0, 0, 0)).withUnsafeBytes { Motion($0)! }
            (motion.pitch, motion.yaw, motion.accelerationX) = (pitch, yaw, x)
            return motion
        }
        /// Three seconds of samples; returns the last one corrected.
        func run(_ calibrator: inout StillnessCalibrator, from start: Double, _ sample: (Int) -> Motion) -> Motion {
            (0..<100).map { calibrator.correct(sample($0), at: start + Double($0) * 0.03) }.last!
        }
        func noise(_ index: Int) -> Float { index.isMultiple(of: 2) ? 0.3 : -0.3 }

        var calibrator = StillnessCalibrator()
        #expect(calibrator.correct(motion(20, 1), at: 0).pitch == 20, "unchanged until it is known")
        let still = run(&calibrator, from: 1) { motion(1.1 + noise($0), -0.9) }
        #expect(abs(still.pitch) < 0.35 && abs(still.yaw) < 0.05)

        // Turning, tilting and moving keep the drift found before
        let turning = run(&calibrator, from: 10) { _ in motion(40, -0.9) }
        #expect(abs(turning.pitch - 38.9) < 0.1)
        let shaking = run(&calibrator, from: 20) { motion(noise($0) * 10, 2) }
        #expect(abs(shaking.yaw - 2.9) < 0.05)
        let sliding = run(&calibrator, from: 30) { motion(3, 3, noise($0)) }
        #expect(abs(sliding.pitch - 1.9) < 0.1)
    }

    @Test func disconnectLetsGoOfEverything() async throws {
        server.setConnected(true)
        try await subscribe()
        let engine = InputEngine(
            layout: Configuration.standard.defaultLayout.resolved(), output: RecordingOutput(), dsu: server
        )
        engine.process(report(.a, lx: 4095))
        #expect(try #require(client.receive())[37] == 0x20)
        engine.reset()
        let last = try #require(client.receive())
        #expect(last[36] == 0 && last[37] == 0 && last[40..<44].allSatisfy { $0 == 128 })
    }

    @Test func reportsWithoutMotionAreIgnored() {
        let engine = InputEngine(layout: Configuration.standard.defaultLayout.resolved(), output: RecordingOutput())
        #expect(!engine.processMotion([UInt8](repeating: 0, count: 63)))
        #expect(!engine.processMotion([1, 2, 3]))
        #expect(engine.snapshot.motionCount == 0)
    }

    @Test func survivesGarbage() throws {
        client.send(Array("garbage".utf8))
        client.send(Array("DSUC".utf8) + [UInt8](repeating: 0, count: 10))
        client.request(0xDEAD_BEEF)
        client.request(0x100001, [99, 0, 0, 0])
        client.request(0x100001, [0xFF, 0xFF, 0xFF, 0xFF, 0])
        client.request(0x100000)
        #expect(hasValidHeader(try #require(client.receive()), type: 0x100000))
    }

    @Test func engineFeedsTheServer() async throws {
        try await subscribe()
        let engine = InputEngine(
            layout: Configuration.standard.defaultLayout.resolved(), output: RecordingOutput(), dsu: server
        )
        engine.process(report(.a, ly: 4095))
        let packet = try #require(client.receive())
        #expect(packet[37] == 0x20)
        #expect(packet[41] >= 254)
        #expect(packet[42] == 128)
    }
}
