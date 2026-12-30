import Foundation

/// Notices when a Bluetooth connection gets bad, so the log can tell a weak
/// signal from delays elsewhere.
///
/// `now` is in seconds, from any clock that only moves forward.
public struct LinkMonitor: Sendable {
    /// The controller sends many reports a second. A pause this long is felt in a game.
    static let pause = 0.1
    /// Below this many dBm, reports start to get lost.
    static let weakSignal = -70
    static let period = 60.0
    private static let keptSignals = 6

    private var start: Double?
    private var last: Double?
    private var reports = 0, pauses = 0
    private var longest = 0.0
    private var weakest: Int?
    private var signals: [Int] = []

    public init() {}

    /// Returns a line for the log after a minute that had problems.
    public mutating func received(at now: Double) -> String? {
        if let last, now - last >= Self.pause {
            pauses += 1
            longest = max(longest, now - last)
        }
        last = now
        reports += 1
        guard let start else {
            self.start = now
            return nil
        }
        guard now - start >= Self.period else { return nil }
        defer {
            self.start = now
            (reports, pauses, longest, weakest) = (0, 0, 0, nil)
        }
        return pauses > 0 || weakest ?? 0 <= Self.weakSignal ? summary(at: now) : nil
    }

    public mutating func measured(signal: Int) {
        // 127 stands for no reading
        guard signal < 0 else { return }
        weakest = min(weakest ?? signal, signal)
        signals = signals.suffix(Self.keptSignals - 1) + [signal]
    }

    /// What led up to a lost connection.
    public func summary(at now: Double) -> String {
        let seconds = now - (start ?? now)
        let silence = now - (last ?? now)
        var text = "\(reports) reports in \(Int(seconds.rounded())) s, \(pauses) pauses"
        if pauses > 0 { text += " up to \(Int((longest * 1000).rounded())) ms" }
        if silence >= Self.pause { text += ", silent for the last \(Int((silence * 1000).rounded())) ms" }
        return text + ", signal " + (signals.isEmpty ? "unknown" : signals.map(String.init).joined(separator: " ") + " dBm")
    }
}
