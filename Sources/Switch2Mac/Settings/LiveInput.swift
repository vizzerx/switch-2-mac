import Switch2Core
import SwiftUI

/// The controller's current input, sampled only while the settings are open.
@MainActor @Observable
final class LiveInput {
    private(set) var active = InputMask()
    private(set) var axes = StickAxes()
    private(set) var reportsPerSecond = 0

    func follow(_ model: AppModel) async {
        defer { update(InputEngine.Snapshot()); reportsPerSecond = 0 }
        guard model.isConnected else { return }
        let clock = ContinuousClock()
        var lastCount = model.engine.snapshot.reportCount
        var lastTime = clock.now
        while !Task.isCancelled {
            let snapshot = model.engine.snapshot
            update(snapshot)
            let elapsed = lastTime.duration(to: clock.now)
            if elapsed >= .seconds(1) {
                reportsPerSecond = Int((Double(snapshot.reportCount - lastCount) / (elapsed / .seconds(1))).rounded())
                lastCount = snapshot.reportCount
                lastTime = clock.now
            }
            try? await Task.sleep(for: .milliseconds(33))
        }
    }

    /// Assigns only what changed, so views that show the rest do not redraw.
    private func update(_ snapshot: InputEngine.Snapshot) {
        if active != snapshot.active { active = snapshot.active }
        if axes != snapshot.axes { axes = snapshot.axes }
    }
}
