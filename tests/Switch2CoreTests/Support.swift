import Foundation
import os
@testable import Switch2Core

/// Records key transitions instead of sending them.
final class RecordingOutput: KeyOutput {
    private let log = OSAllocatedUnfairLock(initialState: [String]())

    func send(_ key: Key, down: Bool, held: KeySet) {
        log.withLock { $0.append((down ? "+" : "-") + key.token) }
    }

    /// Everything since the last call, such as `["+z", "-z"]`.
    func take() -> [String] {
        log.withLock { events in
            defer { events = [] }
            return events
        }
    }
}

func report(
    _ inputs: PadButton..., lx: UInt16 = 2048, ly: UInt16 = 2048, rx: UInt16 = 2048, ry: UInt16 = 2048
) -> [UInt8] {
    let bits = inputs.reduce(UInt32(0)) { $0 | 1 << UInt32(PadInput.button($1).index) }
    func pack(_ x: UInt16, _ y: UInt16) -> [UInt8] {
        [UInt8(x & 0xFF), UInt8(x >> 8) | UInt8(y & 0x0F) << 4, UInt8(y >> 4)]
    }
    return [0, 0, UInt8(bits & 0xFF), UInt8(bits >> 8 & 0xFF), UInt8(bits >> 16)] + pack(lx, ly) + pack(rx, ry)
}

/// Input report 0x05 with centred sticks and motion data in raw units.
func motionReport(acceleration: (Int16, Int16, Int16), rotation: (Int16, Int16, Int16)) -> [UInt8] {
    let values = [acceleration.0, acceleration.1, acceleration.2, rotation.0, rotation.1, rotation.2]
    return [UInt8](repeating: 0, count: 10) + [0x00, 0x08, 0x80, 0x00, 0x08, 0x80]
        + [UInt8](repeating: 0, count: 0x20)
        + values.flatMap { withUnsafeBytes(of: $0.littleEndian, Array.init) } + [0, 0, 0]
}

extension InputEngine {
    @discardableResult
    func processMotion(_ bytes: [UInt8], at time: Double = ProcessInfo.processInfo.systemUptime) -> Bool {
        bytes.withUnsafeBytes { processMotion($0, at: time) }
    }
    func process(_ bytes: [UInt8]) { bytes.withUnsafeBytes { process($0) } }
    func process(_ bytes: [UInt8], at time: Double) { bytes.withUnsafeBytes { process($0, at: time) } }
}

func parse(_ json: String) throws -> ParsedConfiguration {
    try Configuration.parse(JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any])
}

func hex(_ string: String) -> [UInt8] {
    let digits = Array(string.filter { !$0.isWhitespace })
    return stride(from: 0, to: digits.count, by: 2).map { UInt8(String(digits[$0...$0 + 1]), radix: 16)! }
}

func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "Switch2CoreTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
