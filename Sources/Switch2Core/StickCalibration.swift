/// Centre and per-direction travel of one axis. Travel is asymmetric.
public struct AxisCalibration: Equatable, Sendable {
    public var center: UInt16 = 2048
    public var positiveTravel: UInt16 = 2048
    public var negativeTravel: UInt16 = 2048

    public init() {}

    init(center: UInt16, positiveTravel: UInt16, negativeTravel: UInt16) {
        self.center = center
        self.positiveTravel = positiveTravel
        self.negativeTravel = negativeTravel
    }

    /// Raw 12-bit reading to -1...1.
    public func value(_ raw: UInt16) -> Float {
        let delta = Float(raw) - Float(center)
        let travel = Float(delta >= 0 ? positiveTravel : negativeTravel)
        return max(-1, min(1, delta / travel))
    }
}

public struct StickCalibration: Equatable, Sendable {
    public struct Stick: Equatable, Sendable {
        public var x = AxisCalibration()
        public var y = AxisCalibration()

        public init() {}

        /// Decodes a factory block. Nil when it is missing, erased (all 0xFF)
        /// or implausible, so such a controller keeps the nominal range.
        public init?(factoryBlock data: [UInt8]) {
            guard data.count >= ControllerCommand.stickBlockLength else { return nil }
            let center = unpack12BitPair(data[0], data[1], data[2])
            let positive = unpack12BitPair(data[3], data[4], data[5])
            let negative = unpack12BitPair(data[6], data[7], data[8])
            // An erased block reads 4095 everywhere and fails these checks too.
            guard [center.0, center.1].allSatisfy({ (1201..<2900).contains($0) }),
                  [positive.0, positive.1, negative.0, negative.1]
                    .allSatisfy({ (601...2048).contains($0) })
            else { return nil }
            x = AxisCalibration(center: center.0, positiveTravel: positive.0, negativeTravel: negative.0)
            y = AxisCalibration(center: center.1, positiveTravel: positive.1, negativeTravel: negative.1)
        }
    }

    public var left = Stick()
    public var right = Stick()

    public init() {}

    public func axes(_ report: InputReport) -> StickAxes {
        StickAxes(
            leftX: left.x.value(report.leftX), leftY: left.y.value(report.leftY),
            rightX: right.x.value(report.rightX), rightY: right.y.value(report.rightY)
        )
    }
}
