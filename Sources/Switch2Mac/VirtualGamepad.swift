import AppKit
import ApplicationServices
import os
import Switch2Core

/// The game controller that games see instead of the real one.
///
/// macOS only lets apps with an entitlement from Apple create one. OpenJoystickDriver
/// has it, so a copy of it comes with this app and runs while it is needed. It is
/// started as a child process: macOS then counts the Accessibility permission of
/// this app for it, and there is nothing else to allow.
/// The states of the controller go to its command line tool, one per line.
final class VirtualGamepad: @unchecked Sendable {
    enum State: Equatable, Sendable {
        case off, starting, needsPermission, ready
        case failed(String)
    }

    private struct PermissionList: Decodable {
        struct Item: Decodable { let id, state: String }
        let items: [Item]
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
    }

    /// Services of macOS that the driver has no setting to stay away from. It carries on without them.
    private enum Limit: String, CaseIterable {
        /// It would connect to the controller as well: a second gamepad for games, and after
        /// a lost connection it gets in the way of the controller finding this app again.
        case bluetooth = "com.apple.server.bluetooth.le.att.xpc"
        /// Places menu bar icons.
        case icon = "com.apple.controlcenter.statusitems"
    }

    private let onState: @Sendable (State) -> Void
    private let onRumble: @Sendable (Rumble) -> Void
    /// Starts and stops things, which takes seconds. Never waited for on the main thread but to quit.
    private let queue = DispatchQueue(label: "virtual-gamepad", qos: .userInitiated)

    // Confined to `queue`
    private var kind: Gamepad.Kind?
    private var state = State.off
    private var driver: Process?
    /// Fewer after failures, in case one of them is what the driver fails on.
    private var limits = Limit.allCases
    private var feed: Process?
    private var feedKind: Gamepad.Kind?
    private var feedStart = Date.distantPast
    private var failures = 0

    /// The newest line that is not written yet. A stalled pipe drops states instead of delaying them.
    private let outbox = OSAllocatedUnfairLock<(pipe: FileHandle?, line: String?)>(initialState: (nil, nil))
    private let writer = DispatchQueue(label: "virtual-gamepad-writer", qos: .userInteractive)

    private static let identifier = "com.openjoystickdriver"
    private static let bundled = Bundle.main.bundleURL
        .appending(path: "Contents/Helpers/OpenJoystickDriver.app", directoryHint: .isDirectory)
    /// The driver is an app or a command line tool depending on the name it is called by.
    private static let tool = AppModel.supportFolder.appending(path: "ojd")

    /// `onRumble` gets what games ask for, on any thread.
    init(onRumble: @escaping @Sendable (Rumble) -> Void, onState: @escaping @Sendable (State) -> Void) {
        self.onRumble = onRumble
        self.onState = onState
        // Left behind, and without an icon to quit it by, if this app ended without warning
        queue.async { [self] in stopDriver() }
    }

    // MARK: Control

    /// Shows games this gamepad, or none.
    func show(_ kind: Gamepad.Kind?) {
        queue.async { [self] in
            guard self.kind != kind else { return }
            self.kind = kind
            failures = 0
            settle()
        }
    }

    /// Tries again, after the permission was given or after a failure.
    func refresh() {
        queue.async { [self] in
            failures = 0
            if kind != nil, feed == nil { settle() }
        }
    }

    /// Ends the gamepad and the driver, then calls `done`. The driver would
    /// otherwise keep a controller on a cable to itself.
    func stop(then done: @escaping @Sendable () -> Void = {}) {
        queue.async { [self] in
            kind = nil
            settle()
            done()
        }
    }

    /// Before the app quits, which a driver that hangs may not hold up for long.
    func stopAndWait() {
        let stopped = DispatchSemaphore(value: 0)
        stop { stopped.signal() }
        guard stopped.wait(timeout: .now() + 8) == .timedOut else { return }
        Log.error("Gamepad: did not stop in time")
        Self.runningBundled?.forceTerminate()
    }

    /// Any thread. `line` comes from `Gamepad.frame`.
    func send(_ line: String) {
        let isIdle = outbox.withLock { outbox in
            guard outbox.pipe != nil else { return false }
            defer { outbox.line = line }
            return outbox.line == nil
        }
        guard isIdle else { return }
        writer.async { [self] in
            let (pipe, line) = outbox.withLock { outbox in
                defer { outbox.line = nil }
                return outbox
            }
            // Fails when the tool is gone, which its termination handler deals with
            if let pipe, let line { try? pipe.write(contentsOf: Data(line.utf8)) }
        }
    }

    // MARK: Driver

    /// Moves everything to where `kind` wants it.
    private func settle() {
        guard let kind else {
            endFeed()
            stopDriver()
            return publish(.off)
        }
        guard AXIsProcessTrusted() else {
            endFeed()
            return publish(.needsPermission)
        }
        do {
            if feed == nil { publish(.starting) }
            try startDriver()
            if feed == nil || feedKind != kind {
                endFeed()
                try startFeed(kind)
            }
            publish(.ready)
        } catch {
            endFeed()
            Log.error("Gamepad: \(error.localizedDescription)")
            retry(after: error.localizedDescription)
        }
    }

    private func retry(after reason: String) {
        failures += 1
        guard failures <= 3 else { return publish(.failed(reason)) }
        publish(.starting)
        // From a clean start
        if failures > 1, driver != nil { limits = failures == 2 ? [.bluetooth] : [] }
        stopDriver()
        queue.asyncAfter(deadline: .now() + Double(failures)) { [self] in
            if feed == nil, kind != nil { settle() }
        }
    }

    private func publish(_ new: State) {
        if state != new { Log.info("Gamepad: \(new)") }
        state = new
        onState(new)
    }

    private static var running: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first { !$0.isTerminated }
    }

    private static var runningBundled: NSRunningApplication? {
        running.flatMap { $0.bundleURL?.standardizedFileURL == bundled.standardizedFileURL ? $0 : nil }
    }

    private func startDriver() throws {
        var app = Self.running?.bundleURL
        if driver?.isRunning != true, app?.standardizedFileURL == Self.bundled.standardizedFileURL {
            // Left behind by a copy of this app that ended without warning
            stopDriver()
            app = nil
        }
        let isOurs = app == nil || driver?.isRunning == true
        if app == nil {
            guard FileManager.default.fileExists(atPath: Self.bundled.path) else {
                throw Failure(errorDescription: tr("OpenJoystickDriver is missing from this app."))
            }
            try launchDriver()
            app = Self.bundled
        }
        // The tool of the copy that runs, which speaks the same protocol
        let executable = app!.appending(path: "Contents/MacOS/OpenJoystickDriver").path
        let files = FileManager.default
        if (try? files.destinationOfSymbolicLink(atPath: Self.tool.path)) != executable {
            try? files.removeItem(at: Self.tool)
            try files.createDirectory(at: AppModel.supportFolder, withIntermediateDirectories: true)
            try files.createSymbolicLink(atPath: Self.tool.path, withDestinationPath: executable)
        }
        _ = try run(["service", "wait", "--timeout", "10"])
        guard try isDriverAllowed() else {
            throw Failure(errorDescription: isOurs
                ? tr("macOS does not let OpenJoystickDriver create the game controller.")
                : tr("Another copy of OpenJoystickDriver is open and lacks permissions. Quit it and try again."))
        }
    }

    /// Starts the driver without its menu bar icon and window, which would look like a second app.
    ///
    /// The window opens at every start that is not a login, so it is hidden and closed at once.
    private func launchDriver() throws {
        Self.prepareSettings()
        let executable = Self.bundled.appending(path: "Contents/MacOS/OpenJoystickDriver")
        let process = Process()
        if !limits.isEmpty {
            let names = limits.map { "(global-name \"\($0.rawValue)\")" }.joined()
            process.executableURL = URL(filePath: "/usr/bin/sandbox-exec")
            process.arguments = ["-p", "(version 1)(allow default)(deny mach-lookup \(names))", executable.path]
        } else {
            process.executableURL = executable
        }
        process.environment = ProcessInfo.processInfo.environment.merging(["OJD_HIDDEN": "1"]) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        driver = process
        Log.info("Gamepad: driver started without \(limits.map { "\($0)" })")
        DispatchQueue.global(qos: .userInitiated).async { Self.closeWindow(of: process) }
    }

    private static func closeWindow(of process: Process) {
        let element = AXUIElementCreateApplication(process.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 1)
        let deadline = Date(timeIntervalSinceNow: 10)
        while process.isRunning, Date.now < deadline {
            if let app = NSRunningApplication(processIdentifier: process.processIdentifier), !app.isHidden { app.hide() }
            var windows: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &windows)
            for window in windows as? [AXUIElement] ?? [] {
                var button: CFTypeRef?
                AXUIElementCopyAttributeValue(window, kAXCloseButtonAttribute as CFString, &button)
                guard let button, CFGetTypeID(button) == AXUIElementGetTypeID() else { continue }
                if AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) == .success { return }
            }
            usleep(10_000)
        }
    }

    /// Without settings of its own the driver would open at login and show what is new.
    private static func prepareSettings() {
        let file = URL.applicationSupportDirectory.appending(path: "OpenJoystickDriver/Settings.plist")
        guard !FileManager.default.fileExists(atPath: file.path),
              let version = Bundle(url: bundled)?.infoDictionary?["CFBundleShortVersionString"] as? String else { return }
        let settings: [String: Any] = [
            "apiVersion": "openjoystickdriver/v1alpha7", "kind": "Settings",
            "launchAtLoginOptOut": true, "lastShownChangelogVersion": version,
        ]
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            try PropertyListSerialization.data(fromPropertyList: settings, format: .xml, options: 0).write(to: file, options: .atomic)
        } catch {
            Log.error("Gamepad: \(error.localizedDescription)")
        }
    }

    /// Leaves a copy alone that the user installed and opened.
    private func stopDriver() {
        defer { driver = nil }
        let app = Self.runningBundled
        guard app != nil || driver?.isRunning == true else { return }
        do { _ = try run(["service", "stop", "--timeout", "5"]) } catch {
            app?.terminate()
            if let driver, driver.isRunning { driver.terminate() }
        }
    }

    private func isDriverAllowed() throws -> Bool {
        let list = try JSONDecoder().decode(PermissionList.self, from: run(["--json", "permission", "list"]))
        return list.items.contains { $0.id == "InputInject" && $0.state == "Granted" }
    }

    private func run(_ arguments: [String]) throws -> Data {
        let process = Process(), output = Pipe()
        process.executableURL = Self.tool
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let timeout = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: timeout)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timeout.cancel()
        guard process.terminationStatus == 0 else {
            throw Failure(errorDescription: tr("OpenJoystickDriver does not answer (\(arguments[0]), \(Int(process.terminationStatus)))."))
        }
        return data
    }

    // MARK: Feed

    private func startFeed(_ kind: Gamepad.Kind) throws {
        let process = Process(), input = Pipe(), commands = Pipe(), messages = Pipe()
        process.executableURL = Self.tool
        process.arguments = ["virtual", "feed", "--as", kind.driverName]
        process.standardInput = input
        process.standardOutput = commands
        process.standardError = messages
        // Writing to a tool that ended must not end this app
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        // The first message says that the gamepad exists, or why not
        let first = DispatchSemaphore(value: 0)
        let text = OSAllocatedUnfairLock(initialState: "")
        messages.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            text.withLock { $0 = String(($0 + String(decoding: data, as: UTF8.self)).suffix(500)) }
            first.signal()
        }
        // One line for each command of a game
        let rest = OSAllocatedUnfairLock(initialState: Data())
        commands.fileHandleForReading.readabilityHandler = { [onRumble] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            let lines = rest.withLock { rest in
                rest.append(data)
                var lines = rest.split(separator: 0x0A, omittingEmptySubsequences: false).map { Data($0) }
                rest = lines.removeLast()
                return lines
            }
            lines.compactMap(Rumble.init(line:)).forEach(onRumble)
        }
        process.terminationHandler = { [weak self, onRumble] process in
            onRumble(.off)
            guard let self else { return }
            queue.async { self.feedEnded(process, text.withLock { $0 }) }
        }
        try process.run()
        feed = process
        feedKind = kind
        _ = first.wait(timeout: .now() + 10)
        Thread.sleep(forTimeInterval: 0.1)  // a refusal ends the tool right after its message
        guard process.isRunning, !text.withLock({ $0.isEmpty }) else {
            throw Failure(errorDescription: tr("OpenJoystickDriver could not create the game controller."))
        }
        let handle = input.fileHandleForWriting
        outbox.withLock { $0 = (handle, nil) }
        feedStart = .now
    }

    private func feedEnded(_ process: Process, _ message: String) {
        guard feed === process else { return }
        Log.error("Gamepad: ended with \(process.terminationStatus). \(message)")
        endFeed()
        // Only failures in a row count
        if Date.now.timeIntervalSince(feedStart) > 60 { failures = 0 }
        if kind != nil { retry(after: tr("OpenJoystickDriver could not create the game controller.")) }
    }

    /// Closing the input takes the gamepad away.
    private func endFeed() {
        outbox.withLock { $0 = (nil, nil) }
        guard let process = feed else { return }
        feed = nil
        feedKind = nil
        // Ends a tool that hangs, and with it a write that waits for it
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        // What is being written goes first
        writer.sync {}
        try? (process.standardInput as? Pipe)?.fileHandleForWriting.close()
    }
}
