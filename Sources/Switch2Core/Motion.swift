/// Accelerometer (g) and gyroscope (degrees per second) in the axes of the DSU protocol.
public struct Motion: Equatable, Sendable {
    public var accelerationX, accelerationY, accelerationZ: Float
    public var pitch, yaw, roll: Float

    /// Bytes in input report 0x05, which has the motion data at 0x2A.
    static let reportLength = 0x3C
    private static let accelerationScale: Float = 8 / 32767
    private static let rotationScale: Float = 2000 / 32767

    /// Decodes input report 0x05. Nil when it is too short or has no motion data.
    ///
    /// Layout and ranges: hid_reports.md in ndeadly/switch2_controller_research.
    /// The axes follow from SDL's SDL_hidapi_switch2.c and Dolphin, which names
    /// the directions of both the SDL and the DSU axes.
    public init?(_ bytes: UnsafeRawBufferPointer, bias: GyroBias = GyroBias()) {
        guard bytes.count >= Self.reportLength, bytes[0x30..<0x3C].contains(where: { $0 != 0 }) else { return nil }
        func value(_ offset: Int) -> Float {
            Float(Int16(bitPattern: UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8))
        }
        accelerationX = -value(0x30) * Self.accelerationScale
        accelerationY = -value(0x34) * Self.accelerationScale
        accelerationZ = value(0x32) * Self.accelerationScale
        pitch = value(0x36) * Self.rotationScale - bias.x
        roll = value(0x38) * Self.rotationScale - bias.y
        yaw = bias.z - value(0x3A) * Self.rotationScale
    }
}

/// Finds what is left of the gyroscope's drift whenever the controller lies
/// still, as the factory bias can be off by a degree per second.
struct StillnessCalibrator {
    /// Seconds without movement, and the samples needed in that time.
    private static let duration = 2.0, minimumSamples = 20
    /// Degrees per second and g. Hands move more than this, a table less.
    private static let rotationRange: Float = 2, accelerationRange: Float = 0.03
    /// A slow, steady turn above this is a turn and not drift.
    private static let largestDrift: Float = 5

    private var drift = SIMD3<Float>()
    private var start = 0.0
    private var count = 0
    private var sum = SIMD3<Float>()
    private var low = SIMD8<Float>(), high = SIMD8<Float>()

    /// Takes a sample and returns it without the drift known so far.
    mutating func correct(_ motion: Motion, at time: Double) -> Motion {
        let rotation = SIMD3(motion.pitch, motion.yaw, motion.roll)
        let values = SIMD8(motion.pitch, motion.yaw, motion.roll,
                           motion.accelerationX, motion.accelerationY, motion.accelerationZ, 0, 0)
        low = count == 0 ? values : pointwiseMin(low, values)
        high = count == 0 ? values : pointwiseMax(high, values)
        if count == 0 { (start, sum) = (time, SIMD3()) }
        sum += rotation
        count += 1

        let range = high - low
        if (0..<3).contains(where: { range[$0] > Self.rotationRange })
            || (3..<6).contains(where: { range[$0] > Self.accelerationRange }) {
            count = 0
        } else if time - start >= Self.duration {
            let mean = sum / Float(count)
            if count >= Self.minimumSamples, (0..<3).allSatisfy({ abs(mean[$0]) < Self.largestDrift }) { drift = mean }
            count = 0
        }

        var corrected = motion
        corrected.pitch -= drift.x
        corrected.yaw -= drift.y
        corrected.roll -= drift.z
        return corrected
    }
}

/// What the gyroscope reads at rest, in degrees per second on the controller's own axes.
public struct GyroBias: Equatable, Sendable {
    public var x: Float = 0, y: Float = 0, z: Float = 0

    public init() {}

    /// Three floats in radians per second after a temperature. Nil when a value
    /// is too large for a bias, as in blank memory.
    public init?(factoryBlock data: [UInt8]) {
        guard data.count >= ControllerCommand.gyroBlockLength else { return nil }
        func degrees(_ offset: Int) -> Float {
            let bits = (0..<4).reduce(UInt32(0)) { $0 | UInt32(data[offset + $1]) << UInt32(8 * $1) }
            return Float(bitPattern: bits) * 180 / .pi
        }
        (x, y, z) = (degrees(4), degrees(8), degrees(12))
        // False for NaN as well
        guard [x, y, z].allSatisfy({ abs($0) < 30 }) else { return nil }
    }
}
