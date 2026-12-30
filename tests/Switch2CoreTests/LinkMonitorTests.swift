import Testing
@testable import Switch2Core

@Suite struct LinkMonitorTests {
    /// Reports every 1/64 s up to `end`, which binary fractions hit exactly.
    private func feed(_ monitor: inout LinkMonitor, from start: Double, to end: Double) -> [String] {
        stride(from: start, through: end, by: 1.0 / 64).compactMap { monitor.received(at: $0) }
    }

    @Test func staysQuietWhileAllIsWell() {
        var monitor = LinkMonitor()
        monitor.measured(signal: -50)
        #expect(feed(&monitor, from: 0, to: 200).isEmpty)
    }

    @Test func reportsPausesOnceAMinute() {
        var monitor = LinkMonitor()
        monitor.measured(signal: -52)
        var lines = feed(&monitor, from: 0, to: 10)
        lines += feed(&monitor, from: 10.5, to: 130)
        #expect(lines.count == 1)
        #expect(lines.first?.contains("1 pauses up to 500 ms, signal -52 dBm") == true)
    }

    @Test func reportsAWeakSignal() {
        var monitor = LinkMonitor()
        monitor.measured(signal: 127)
        monitor.measured(signal: -78)
        #expect(feed(&monitor, from: 0, to: 60).first?.hasSuffix("0 pauses, signal -78 dBm") == true)
    }

    @Test func tellsWhatLedUpToADrop() {
        var monitor = LinkMonitor()
        #expect(monitor.summary(at: 5) == "0 reports in 0 s, 0 pauses, signal unknown")
        for signal in -80 ... -70 { monitor.measured(signal: signal) }
        _ = feed(&monitor, from: 0, to: 1)
        #expect(monitor.summary(at: 1.75) == "65 reports in 2 s, 0 pauses, silent for the last 750 ms, signal -75 -74 -73 -72 -71 -70 dBm")
    }
}
