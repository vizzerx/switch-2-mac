import os

/// Turns input reports into key transitions and DSU packets.
///
/// Reports arrive on the Bluetooth queue while settings change on the main
/// thread; a lock guards the state between them.
public final class InputEngine: Sendable {
    /// What the controller is doing now, for display.
    public struct Snapshot: Equatable, Sendable {
        public var active = InputMask()
        public var axes = StickAxes()
        public var reportCount = 0

        public init() {}
    }

    private struct State {
        var layout: ResolvedLayout
        var calibration = StickCalibration()
        var held = KeySet()
        var snapshot = Snapshot()
        var isSuspended = false
        /// Set when keys must be worked out again although no input changed.
        var isStale = false
    }

    private let state: OSAllocatedUnfairLock<State>
    private let output: any KeyOutput
    private let dsu: DSUServer?

    public init(layout: ResolvedLayout, output: any KeyOutput, dsu: DSUServer? = nil) {
        state = OSAllocatedUnfairLock(uncheckedState: State(layout: layout))
        self.output = output
        self.dsu = dsu
    }

    public var snapshot: Snapshot { state.withLockUnchecked { $0.snapshot } }

    /// Handles one report. Anything too short to be one is ignored.
    public func process(_ bytes: UnsafeRawBufferPointer) {
        guard let report = InputReport(bytes) else { return }
        let axes = state.withLockUnchecked { state in
            let axes = state.calibration.axes(report)
            let active = Self.activeInputs(
                report.buttons, axes, previous: state.snapshot.active, threshold: state.layout.threshold
            )
            let changed = active != state.snapshot.active || state.isStale
            state.snapshot.active = active
            state.snapshot.axes = axes
            state.snapshot.reportCount += 1
            if changed, !state.isSuspended {
                state.isStale = false
                hold(state.layout.keys(for: active), in: &state)
            }
            return axes
        }
        dsu?.push(report.buttons, axes)
    }

    /// Switches layout. Keys held under the old one are released first, so
    /// nothing stays down in the app that comes to the front.
    public func setLayout(_ layout: ResolvedLayout) {
        state.withLockUnchecked { state in
            guard state.layout != layout else { return }
            state.layout = layout
            release(&state)
        }
    }

    public func setCalibration(_ calibration: StickCalibration) {
        state.withLockUnchecked { $0.calibration = calibration }
    }

    /// While suspended, input is still tracked and sent to DSU clients but
    /// presses no keys.
    public func setSuspended(_ suspended: Bool) {
        state.withLockUnchecked { state in
            guard state.isSuspended != suspended else { return }
            state.isSuspended = suspended
            release(&state)
        }
    }

    public func releaseAllKeys() {
        state.withLockUnchecked { release(&$0) }
    }

    /// Forgets the controller's state after a disconnect.
    public func reset() {
        state.withLockUnchecked { state in
            release(&state)
            state.snapshot = Snapshot()
            state.calibration = StickCalibration()
        }
    }

    private func release(_ state: inout State) {
        hold(KeySet(), in: &state)
        state.isStale = true
    }

    /// Moves from the held keys to `wanted`. Working with the whole set means a
    /// key shared by two inputs stays down until both are released.
    private func hold(_ wanted: KeySet, in state: inout State) {
        let modifiers = SystemKeyOutput.modifierKeys
        let released = state.held.subtracting(wanted)
        let pressed = wanted.subtracting(state.held)
        var held = state.held

        func send(_ keys: KeySet, down: Bool) {
            keys.forEach { key in
                if down { held.insert(key) } else { held.remove(key) }
                output.send(key, down: down, held: held)
            }
        }
        // Modifiers go down before the keys they modify and up after them
        let releasedModifiers = released.intersection(modifiers)
        let pressedModifiers = pressed.intersection(modifiers)
        send(released.subtracting(modifiers), down: false)
        send(releasedModifiers, down: false)
        send(pressedModifiers, down: true)
        send(pressed.subtracting(modifiers), down: true)
        state.held = wanted
    }

    /// Adds stick directions to the buttons. A direction activates above the
    /// threshold and stays active down to 80 % of it, so a stick resting near
    /// the threshold does not chatter.
    static func activeInputs(
        _ buttons: InputMask, _ axes: StickAxes, previous: InputMask, threshold: Float
    ) -> InputMask {
        var bits = buttons.bits
        // Same order as PadInput.allCases
        let values = (
            axes.leftY, -axes.leftY, -axes.leftX, axes.leftX,
            axes.rightY, -axes.rightY, -axes.rightX, axes.rightX
        )
        func add(_ value: Float, _ offset: Int) {
            let bit = UInt32(1) << UInt32(InputMask.buttonCount + offset)
            if value > (previous.bits & bit != 0 ? threshold * 0.8 : threshold) { bits |= bit }
        }
        add(values.0, 0); add(values.1, 1); add(values.2, 2); add(values.3, 3)
        add(values.4, 4); add(values.5, 5); add(values.6, 6); add(values.7, 7)
        return InputMask(bits: bits)
    }
}
