import Foundation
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
        public var motionCount = 0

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
        /// The inputs whose keys are held.
        var keyed = InputMask()
        var motion: Motion?
        var motionTime: TimeInterval = 0
        var gyroBias = GyroBias()
        var stillness = StillnessCalibrator()
        var shortcut = Shortcut()
        var gamepad: Gamepad?
        /// When the player last did something, and where the sticks were then.
        var activity = ProcessInfo.processInfo.systemUptime
        var restingAxes = StickAxes()
    }

    public typealias Gamepad = @Sendable (InputMask, StickAxes) -> Void

    /// A button that does something else when it is held. Its own key has to
    /// wait until the button is up, so it is sent as a short tap.
    private struct Shortcut {
        enum Phase { case up, down, fired, tapping }

        var button: PadButton?
        var action: (@Sendable () -> Void)?
        var phase = Phase.up
        /// Tells a timer that the press it was started for is over.
        var generation = 0
    }

    /// How far a stick has to move to count as used. One at rest wanders a little.
    private static let idleWander: Float = 0.1

    private let state: OSAllocatedUnfairLock<State>
    private let output: any KeyOutput
    private let dsu: DSUServer?
    private let holdDuration: TimeInterval
    /// Long enough for a game that reads the keyboard once per frame.
    private static let tapDuration: TimeInterval = 0.05
    private let timers = DispatchQueue(label: "input-shortcut", qos: .userInteractive)

    public init(
        layout: ResolvedLayout, output: any KeyOutput, dsu: DSUServer? = nil, holdDuration: TimeInterval = 0.5
    ) {
        self.holdDuration = holdDuration
        state = OSAllocatedUnfairLock(uncheckedState: State(layout: layout))
        self.output = output
        self.dsu = dsu
    }

    public var snapshot: Snapshot { state.withLockUnchecked { $0.snapshot } }

    /// Handles one report. Anything too short to be one is ignored.
    public func process(
        _ bytes: UnsafeRawBufferPointer, at now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        guard let report = InputReport(bytes) else { return }
        handle(report, at: now) { _ in }
    }

    /// Handles one report of the motion characteristic, which has the buttons
    /// and sticks too. Returns whether it had motion data.
    @discardableResult
    public func processMotion(
        _ bytes: UnsafeRawBufferPointer, at now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> Bool {
        guard let report = InputReport(motionReport: bytes) else { return false }
        var hasMotion = false
        handle(report, at: now) { state in
            guard let motion = Motion(bytes, bias: state.gyroBias) else { return }
            state.motion = state.stillness.correct(motion, at: now)
            state.motionTime = now
            state.snapshot.motionCount += 1
            hasMotion = true
        }
        return hasMotion
    }

    /// Seconds since a button changed or a stick moved. A button that something
    /// lies on does not count.
    public func idleTime(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
        state.withLockUnchecked { now - $0.activity }
    }

    /// Counts from now on, for a new connection.
    public func restartIdleTime(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        state.withLockUnchecked { $0.activity = now }
    }

    private func handle(_ report: InputReport, at now: TimeInterval, update: (inout State) -> Void) {
        let (axes, motion, motionTime, gamepad) = state.withLockUnchecked { state in
            update(&state)
            let axes = state.calibration.axes(report)
            let active = Self.activeInputs(
                report.buttons, axes, previous: state.snapshot.active, threshold: state.layout.threshold
            )
            if active != state.snapshot.active || axes.differ(from: state.restingAxes, by: Self.idleWander) {
                state.activity = now
                state.restingAxes = axes
            }
            state.snapshot.active = active
            state.snapshot.axes = axes
            state.snapshot.reportCount += 1
            trackShortcut(&state)
            updateKeys(&state)
            return (axes, state.motion, state.motionTime, state.gamepad)
        }
        gamepad?(report.buttons, axes)
        dsu?.push(report.buttons, axes, motion: motion, motionTime: motion == nil ? nil : motionTime)
    }

    /// Hands every state of the controller to `gamepad`. The one before it is
    /// told that all is let go.
    public func setGamepad(_ gamepad: Gamepad?) {
        let old = state.withLockUnchecked { state in
            defer { state.gamepad = gamepad }
            return state.gamepad
        }
        old?(InputMask(), StickAxes())
    }

    public func setGyroBias(_ bias: GyroBias) {
        state.withLockUnchecked { $0.gyroBias = bias }
    }

    /// Back to sending no motion, instead of the last sample for ever.
    public func clearMotion() {
        state.withLockUnchecked { $0.motion = nil }
    }

    /// Runs `action` when `button` is held. Nil turns the shortcut off.
    public func setShortcut(_ button: PadButton?, action: @escaping @Sendable () -> Void) {
        state.withLockUnchecked { state in
            state.shortcut.action = action
            guard state.shortcut.button != button else { return }
            state.shortcut.button = button
            // A button that is down now has to come up first
            state.shortcut.phase = button.map { state.snapshot.active.contains(.button($0)) } ?? false ? .fired : .up
            state.shortcut.generation += 1
            state.isStale = true
        }
    }

    private func trackShortcut(_ state: inout State) {
        guard let button = state.shortcut.button else { return }
        let isDown = state.snapshot.active.contains(.button(button))
        switch (state.shortcut.phase, isDown) {
        case (.up, true), (.tapping, true):
            state.shortcut.phase = .down
            after(holdDuration, &state) { state in
                state.shortcut.phase = .fired
                return state.shortcut.action
            }
        case (.down, false):
            state.shortcut.phase = .tapping
            after(Self.tapDuration, &state) { [self] state in
                state.shortcut.phase = .up
                updateKeys(&state)
                return nil
            }
        case (.fired, false):
            state.shortcut.phase = .up
        default:
            break
        }
    }

    /// Runs `step` later unless the button changes first, then what it returns, unlocked.
    /// A timer, because some firmwares send no reports while nothing changes.
    private func after(
        _ delay: TimeInterval, _ state: inout State,
        _ step: @escaping @Sendable (inout State) -> (@Sendable () -> Void)?
    ) {
        state.shortcut.generation += 1
        let generation = state.shortcut.generation
        timers.asyncAfter(deadline: .now() + delay) { [weak self] in
            let action = self?.state.withLockUnchecked { state in
                state.shortcut.generation == generation ? step(&state) : nil
            }
            action?()
        }
    }

    private func updateKeys(_ state: inout State) {
        var inputs = state.snapshot.active
        if let button = state.shortcut.button {
            let bit = UInt32(1) << UInt32(PadInput.button(button).index)
            if state.shortcut.phase == .tapping { inputs.bits |= bit } else { inputs.bits &= ~bit }
        }
        guard !state.isSuspended, inputs != state.keyed || state.isStale else { return }
        state.isStale = false
        state.keyed = inputs
        hold(state.layout.keys(for: inputs), in: &state)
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
        let gamepad = state.withLockUnchecked { state in
            release(&state)
            state.snapshot = Snapshot()
            state.calibration = StickCalibration()
            state.motion = nil
            state.gyroBias = GyroBias()
            state.shortcut.phase = .up
            state.shortcut.generation += 1
            return state.gamepad
        }
        // Games would go on with the last buttons and sticks otherwise
        gamepad?(InputMask(), StickAxes())
        dsu?.push(InputMask(), StickAxes())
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

private extension StickAxes {
    func differ(from other: StickAxes, by distance: Float) -> Bool {
        abs(leftX - other.leftX) > distance || abs(leftY - other.leftY) > distance
            || abs(rightX - other.rightX) > distance || abs(rightY - other.rightY) > distance
    }
}
