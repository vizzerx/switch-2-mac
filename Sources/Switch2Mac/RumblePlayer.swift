import Foundation
import Switch2Core

/// Keeps the controller rumbling the way the game last asked for.
final class RumblePlayer: @unchecked Sendable {
    private let send: @Sendable (RumbleSignal.Connection, [UInt8]) -> Void
    private let queue = DispatchQueue(label: "rumble", qos: .userInteractive)

    // Confined to `queue`
    private var signal = RumbleSignal()
    private var timer: DispatchSourceTimer?
    private var connection: RumbleSignal.Connection?
    private var strength = RumbleStrength.off
    private var followsGames = false
    private var hasLogged = false

    init(send: @escaping @Sendable (RumbleSignal.Connection, [UInt8]) -> Void) {
        self.send = send
    }

    /// `followsGames` is off while the controller presses keys.
    func configure(_ connection: RumbleSignal.Connection?, strength: RumbleStrength, followsGames: Bool) {
        queue.async { [self] in
            if connection != self.connection {
                finish()
                self.connection = connection
                hasLogged = false
            }
            self.strength = strength
            if !followsGames, self.followsGames { play(.off) }
            self.followsGames = followsGames
        }
    }

    /// Any thread.
    func follow(_ rumble: Rumble) {
        queue.async { [self] in
            guard followsGames else { return }
            if !hasLogged, rumble != .off {
                hasLogged = true
                Log.info("Rumble: first one from a game, \(rumble)")
            }
            play(rumble)
        }
    }

    func test() {
        queue.async { [self] in play(Rumble(low: 1, high: 1, duration: 0.5)) }
    }

    /// Before the connection ends.
    func stopNow() {
        queue.sync { finish() }
    }

    private var now: Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

    private func play(_ rumble: Rumble) {
        guard connection != nil else { return }
        signal.play(rumble, scale: strength.scale, at: now)
        guard timer == nil, !signal.isOver else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: RumbleSignal.interval, leeway: .milliseconds(1))
        timer.setEventHandler { [weak self] in self?.tick() }
        self.timer = timer
        timer.resume()
    }

    private func tick() {
        guard let connection, let report = signal.next(at: now, over: connection) else { return stopTimer() }
        send(connection, report)
    }

    private func finish() {
        guard timer != nil, let connection else { return }
        signal.play(.off, scale: 0, at: now)
        while let report = signal.next(at: now, over: connection) { send(connection, report) }
        stopTimer()
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }
}
