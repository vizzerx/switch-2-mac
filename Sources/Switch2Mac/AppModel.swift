import AppKit
import CoreBluetooth
import ServiceManagement
import Switch2Core
import UserNotifications

/// App state for the menu and the settings window.
@MainActor @Observable
final class AppModel {
    private(set) var configuration: Configuration
    private(set) var phase = ControllerLink.Phase.idle
    /// Why the last connection attempt ended, until the next one.
    private(set) var connectionError: String?
    private(set) var configurationIssue: String?
    private(set) var dsuError: String?
    private(set) var isDSURunning = false
    private(set) var isCalibrated = false
    /// Nil while unknown or not connected.
    private(set) var power: PowerInfo?
    private(set) var motion = ControllerLink.MotionState.off
    private(set) var activeProfileID: Profile.ID?
    private(set) var canPostKeys = AXIsProcessTrusted()
    private(set) var bluetoothAccess = Access.current
    /// Whether the Accessibility prompt was shown since the app started.
    private(set) var hasRequestedKeys = false

    enum Access {
        case allowed, denied, undecided

        static var current: Access {
            switch CBManager.authorization {
            case .allowedAlways: .allowed
            case .notDetermined: .undecided
            default: .denied
            }
        }
    }

    let engine: InputEngine
    @ObservationIgnored let dsu = DSUServer()
    @ObservationIgnored let updater = Updater()
    @ObservationIgnored private var link: ControllerLink!
    @ObservationIgnored private var cable: CableLink!
    /// Whether the controller is on a cable, which takes the place of Bluetooth.
    private(set) var isWired = false
    @ObservationIgnored private var isOwnWindowInFront = false
    @ObservationIgnored private var store: ConfigurationStore
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private let banner = ScreenBanner()
    /// One warning per discharge, not one each time the level flickers.
    @ObservationIgnored private var hasWarnedOfLowBattery = false
    @ObservationIgnored private var frontmostIdentifiers: [String] = []

    static let supportFolder = URL.applicationSupportDirectory.appending(path: AppInfo.name)
    private static let legacyFile = URL.applicationSupportDirectory
        .appending(path: "Switch2Bridge/mappings.json")

    var configurationFile: URL { store.file }

    init() {
        var store = ConfigurationStore(
            file: Self.supportFolder.appending(path: "mappings.json"), importingFrom: Self.legacyFile
        )
        let loaded = store.load()
        self.store = store
        configuration = loaded.configuration
        engine = InputEngine(
            layout: loaded.configuration.defaultLayout.resolved(), output: SystemKeyOutput(), dsu: dsu
        )
        link = ControllerLink(engine: engine) { [weak self] event in
            // The end of the Bluetooth connection may be reported after the cable took over
            Task { @MainActor in if let self, !self.isWired { self.handle(event) } }
        }
        cable = CableLink(engine: engine) { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        report(loaded)
        syncDSU()
        observeSystem()
        followFrontmostApp(NSWorkspace.shared.frontmostApplication)
        configureLink()
        configureShortcut()
        connectIfAutomatic()
        followCableMode()
        cable.watch()
    }

    // MARK: Connection

    func connect() {
        guard !isWired else { return }
        connectionError = nil
        refreshPermissions()
        // The port may have been freed since, for example by quitting another bridge
        if dsuError != nil { syncDSU() }
        link.connect()
    }

    /// Never the first to use Bluetooth, which would show the system's prompt
    /// before the setup assistant explains it.
    private func connectIfAutomatic() {
        if configuration.connectsAutomatically, bluetoothAccess == .allowed, phase == .idle { connect() }
    }

    func setConnectsAutomatically(_ automatic: Bool) {
        update { $0.connectsAutomatically = automatic }
        if automatic { connectIfAutomatic() } else if phase == .waiting { disconnect() }
    }

    private func configureLink() {
        link.configure(
            address: configuration.controllerAddress,
            inputCharacteristic: configuration.inputCharacteristic,
            automatic: configuration.connectsAutomatically
        )
        link.setMotion(configuration.sendsMotion && configuration.dsu.isEnabled)
    }

    private func configureShortcut() {
        // If no app gets keys there is no layout to switch, and the button belongs to the game
        engine.setShortcut(isWired && !configuration.uses(.keys) ? nil : configuration.nextProfileButton) { [weak self] in
            Task { @MainActor in self?.switchToNextProfile() }
        }
    }

    private func switchToNextProfile() {
        update { $0.mode = $0.nextMode }
        let isAutomatic = configuration.mode == .automatic
        banner.show(
            isAutomatic ? tr("Automatic") : activeProfileName,
            detail: isAutomatic ? activeProfileName : isGamepad ? tr("Games see a game controller.") : nil
        )
    }

    /// Set after a button press that only called the console.
    private(set) var needsSync = false
    @ObservationIgnored private var wiredName = ""

    var isConnected: Bool { if case .connected = phase { true } else { false } }

    /// Whether games read the controller itself instead of keys.
    var isGamepad: Bool {
        isWired && configuration.cableMode(for: configuration.profiles.first { $0.id == activeProfileID }) == .controller
    }

    func disconnect() { link.disconnect() }

    func toggleConnection() {
        guard !isWired else { return }  // unplugging is what ends that
        if phase == .idle { connect() } else { disconnect() }
    }

    /// Leaves no key held, no unsaved change and no open port behind.
    func shutDown() {
        link.disconnectAndWait()
        engine.releaseAllKeys()
        SDLSupport.set(false)
        SDLSupport.finish()
        dsu.stop()
        if pendingSave != nil { saveNow() }
        Log.info("Quit")
        Log.flush()
    }

    private func handle(_ event: CableLink.Event) {
        switch event {
        case .plugged(let name):
            isWired = true
            wiredName = name
            link.disconnectAndWait()
            handle(.phase(.connecting))
            motion = .off
            connectionError = nil
            cable.start()
        case .started(let calibrated):
            guard isWired else { return }
            followCableMode()
            handle(.phase(.connected(name: wiredName, identifier: "")))
            isCalibrated = calibrated
        case .power(let power):
            handle(ControllerLink.Event.power(power))
        case .failed(let reason):
            guard isWired else { return }
            isWired = false
            handle(.phase(.idle))
            followCableMode()
            connectIfAutomatic()
            // Last, because a new connection clears the problem before it
            handle(.problem(tr("The controller did not start on the cable. Unplug it and plug it in again. \(reason)")))
        case .unplugged:
            guard isWired else { return }
            isWired = false
            handle(.phase(.idle))
            followCableMode()
            connectIfAutomatic()
        }
    }

    /// Keys and gamepad at once would make a game react twice.
    private func followCableMode() {
        suspendKeys()
        configureShortcut()
        SDLSupport.set(configuration.uses(.controller))
    }

    private func suspendKeys() {
        engine.setSuspended(isOwnWindowInFront || isGamepad)
    }

    private func handle(_ event: ControllerLink.Event) {
        switch event {
        case .phase(let phase):
            let wasConnected = isConnected
            self.phase = phase
            dsu.setConnected(isConnected)
            if isConnected || phase == .idle { needsSync = false }
            if isConnected {
                connectionError = nil
                if !wasConnected {
                    banner.show(
                        tr("Controller connected"),
                        detail: isGamepad ? tr("Games see a game controller.") : tr("Layout: \(activeProfileName)"),
                        style: .success
                    )
                }
            } else {
                isCalibrated = false
                power = nil
                dsu.setPower(nil)
            }
        case .problem(let message):
            connectionError = message
            if let message { notify(tr("Not connected"), message) }
        case .notice(let message):
            notify(tr("Controller"), message)
        case .needsSync:
            needsSync = true
            banner.show(tr("Hold SYNC on the controller"), detail: tr("Other buttons only call the console."), style: .warning)
        case .foundInputCharacteristic(let uuid):
            update { $0.inputCharacteristic = uuid }
        case .calibrated:
            isCalibrated = true
        case .power(let power):
            // May arrive after the disconnect it was sent before
            guard isConnected else { return }
            self.power = power
            dsu.setPower(power)
            warnOfLowBattery(power)
        case .motion(let state):
            motion = state
        }
    }

    private func warnOfLowBattery(_ power: PowerInfo) {
        if power.isLow, !hasWarnedOfLowBattery {
            hasWarnedOfLowBattery = true
            notify(tr("Controller battery is low"), tr("About \(power.percent)% left."), identifier: "battery")
        } else if power.isPluggedIn || power.level >= 3 {
            hasWarnedOfLowBattery = false
        }
    }

    // MARK: Configuration

    /// Applies a change at once and saves it shortly after, so dragging a
    /// slider does not write the file for every step.
    func update(_ change: (inout Configuration) -> Void) {
        var new = configuration
        change(&new)
        guard new != configuration else { return }
        let dsuChanged = new.dsu != configuration.dsu
        let cableChanged = [CableMode.controller, .keys].contains { new.uses($0) != configuration.uses($0) }
        configuration = new
        applyProfile()
        configureLink()
        if cableChanged { followCableMode() } else { configureShortcut() }
        if dsuChanged { syncDSU() }
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func reloadConfiguration() {
        if pendingSave != nil { saveNow() }
        let activeName = configuration.profiles.first { $0.id == activeProfileID }?.name
        let loaded = store.load()
        engine.releaseAllKeys()
        configuration = loaded.configuration
        activeProfileID = configuration.profiles.first { $0.name == activeName }?.id
        report(loaded)
        applyProfile()
        configureLink()
        followCableMode()
        syncDSU()
    }

    private func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        do {
            try store.save(configuration)
            configurationIssue = nil
        } catch {
            configurationIssue = tr("Could not save the settings. \(error.localizedDescription)")
            Log.error(configurationIssue!)
        }
    }

    private func report(_ loaded: ConfigurationStore.LoadResult) {
        if loaded.wasImported { Log.info("Imported the settings of Switch2 Bridge") }
        Log.info("Loaded \(store.file.path) with \(loaded.configuration.profiles.count) profiles")
        configurationIssue = loaded.error
            ?? (loaded.warnings.isEmpty ? nil : loaded.warnings.joined(separator: "\n"))
        if let configurationIssue { Log.error(configurationIssue) }
    }

    // MARK: Profiles

    /// For display: the default layout has a translated name.
    var activeProfileName: String {
        configuration.profiles.first { $0.id == activeProfileID }?.name ?? tr("Default")
    }

    private func observeSystem() {
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.followFrontmostApp(app) }
        }
        // Sent by macOS when an app is allowed or removed under Accessibility
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            // The new state is readable a moment after the notification
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                self?.refreshPermissions()
            }
        }
    }

    private func followFrontmostApp(_ app: NSRunningApplication?) {
        guard let app else { return }
        refreshPermissions()
        // In this app's own window the controller is there to test, not to type,
        // and the profile of the app behind it stays selected.
        let isSelf = app.processIdentifier == ProcessInfo.processInfo.processIdentifier
        isOwnWindowInFront = isSelf
        guard !isSelf else { return suspendKeys() }
        frontmostIdentifiers = app.profileIdentifiers
        applyProfile()
    }

    private func applyProfile() {
        let profile = configuration.profile(forApp: frontmostIdentifiers)
        if profile?.id != activeProfileID {
            activeProfileID = profile?.id
            Log.info("Profile: \(profile?.name ?? Configuration.defaultLayoutName) (in front: \(frontmostIdentifiers.joined(separator: " / ")))")
        }
        engine.setLayout(configuration.resolvedLayout(for: profile))
        // The profile also decides between keys and a game controller
        suspendKeys()
    }

    // MARK: DSU

    private func syncDSU() {
        dsuError = nil
        if configuration.dsu.isEnabled {
            do {
                try dsu.start(host: configuration.dsu.host, port: configuration.dsu.port)
                Log.info("DSU server on \(configuration.dsu.host):\(configuration.dsu.port)")
            } catch {
                dsuError = error.localizedDescription
                Log.error("DSU: \(error.localizedDescription)")
            }
        } else {
            dsu.stop()
        }
        isDSURunning = dsu.port != nil
        dsu.setConnected(isConnected)
    }

    // MARK: Permissions and login

    func refreshPermissions() {
        let access = Access.current
        if bluetoothAccess != access {
            bluetoothAccess = access
            connectIfAutomatic()
        }
        let trusted = AXIsProcessTrusted()
        if canPostKeys != trusted {
            canPostKeys = trusted
            Log.info("Accessibility: \(trusted ? "allowed" : "not allowed")")
        }
    }

    /// Shows the system's prompt the first time, then the list in System Settings.
    ///
    /// macOS ties the permission to the app's signature. When that changed, the
    /// list still shows the app as allowed but the entry no longer counts, and
    /// switching it off and on does not help. So an entry that does not work is
    /// removed before asking. This only runs while the permission is missing.
    func requestKeyPermission() {
        guard !canPostKeys else { return }
        guard !hasRequestedKeys else { return openPrivacySettings("Accessibility") }
        hasRequestedKeys = true
        Task {
            if let identifier = Bundle.main.bundleIdentifier {
                await Self.resetAccessibility(of: identifier)
            }
            // kAXTrustedCheckOptionPrompt, which Swift 6 rejects as a global variable
            AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
    }

    private nonisolated static func resetAccessibility(of identifier: String) async {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/tccutil")
        process.arguments = ["reset", "Accessibility", identifier]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        await withCheckedContinuation { continuation in
            process.terminationHandler = { process in
                Log.info("Cleared the old Accessibility entry: status \(process.terminationStatus)")
                continuation.resume()
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                Log.error("tccutil: \(error.localizedDescription)")
                continuation.resume()
            }
        }
    }

    func requestBluetooth() {
        if bluetoothAccess == .denied { openPrivacySettings("Bluetooth") } else { link.requestBluetooth() }
    }

    func openPrivacySettings(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)")!)
    }

    var opensAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    func setOpensAtLogin(_ enabled: Bool) throws {
        if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    // MARK: Notifications

    private func notify(_ title: String, _ message: String, identifier: String = "connection") {
        // The menu and settings show the same text, so a refusal costs nothing
        guard Bundle.main.bundleIdentifier != nil, !NSApp.isActive else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = message
            // One identifier per topic, so a newer state replaces the older one
            try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
        }
    }
}

extension NSRunningApplication {
    /// Names a profile can match. Games started by a launcher often have no bundle.
    var profileIdentifiers: [String] {
        [bundleIdentifier, localizedName, executableURL?.lastPathComponent].compactMap(\.self)
            .reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}
