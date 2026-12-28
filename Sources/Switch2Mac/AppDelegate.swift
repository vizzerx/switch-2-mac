import AppKit
import Switch2Core
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var model: AppModel!
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var setupWindow: NSWindow?
    private static let setupSeenKey = "setupSeen"

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.info("Starting \(AppInfo.name) \(AppInfo.version)")
        model = AppModel()
        model.showSetup = { [weak self] in self?.showSetup() }
        followLanguage()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        trackStatusIcon()

        // Never the system prompt on its own: it came back at every launch when a
        // stale permission entry was the problem, with no hint what to do.
        if !model.canPostKeys || !UserDefaults.standard.bool(forKey: Self.setupSeenKey) { showSetup() }
        if CommandLine.arguments.contains("--settings") { showSettings() }
    }

    func applicationWillTerminate(_ notification: Notification) { model.shutDown() }

    /// Opening the app again is a way in when the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    /// The status menu and the pages are made anew or follow by themselves.
    private func followLanguage() {
        withObservationTracking {
            NSApp.mainMenu = makeMainMenu()
            setupWindow?.title = tr("Set Up \(AppInfo.name)")
        } onChange: { [weak self] in
            Task { @MainActor in self?.followLanguage() }
        }
    }

    // MARK: Status item

    private func trackStatusIcon() {
        withObservationTracking {
            let (symbol, description) = switch model.phase {
            case .idle: ("gamecontroller", tr("Not connected"))
            case .waiting: ("gamecontroller", tr("Waiting for the controller"))
            case .searching, .connecting, .reconnecting: ("gamecontroller.circle", tr("Searching"))
            case .connected: ("gamecontroller.fill", tr("Connected"))
            }
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "\(AppInfo.name): \(description)")
            image?.isTemplate = true
            statusItem.button?.image = image
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackStatusIcon() }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        model.refreshPermissions()
        menu.removeAllItems()
        menu.addItem(label(model.phase.title))
        if let power = model.power { menu.addItem(label(tr("Battery: \(power.summary)"))) }
        if let error = model.connectionError, !model.isConnected {
            let item = label(error)
            item.attributedTitle = wrapped(error)
            menu.addItem(item)
        }
        if model.isWired {
            menu.addItem(label(tr("Connected by Cable")))
        } else {
            menu.addItem(item(model.phase.actionTitle, #selector(toggleConnection)))
        }
        if !model.canPostKeys {
            menu.addItem(item(tr("Allow Accessibility to Send Keys…"), #selector(showSetup)))
        }
        if model.bluetoothAccess == .denied {
            menu.addItem(item(tr("Allow Bluetooth…"), #selector(showSetup)))
        }

        menu.addItem(.separator())
        let profiles = item(tr("Profile: \(model.activeProfileName)"), nil)
        profiles.isEnabled = true
        profiles.submenu = makeProfileMenu()
        menu.addItem(profiles)
        let output = item(tr("Games See: \((model.isGamepad ? OutputMode.controller : .keys).title)"), nil)
        output.submenu = makeOutputMenu()
        menu.addItem(output)
        menu.addItem(item(tr("Settings…"), #selector(showSettings), key: ","))
        if model.updater.isAvailable {
            menu.addItem(item(tr("Check for Updates…"), #selector(checkForUpdates)))
        }

        menu.addItem(.separator())
        menu.addItem(item(tr("Quit \(AppInfo.name)"), #selector(quit), key: "q"))
    }

    private func makeProfileMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ mode: ProfileMode) {
            let choice = item(title, #selector(chooseProfile))
            choice.representedObject = mode
            choice.state = model.configuration.mode == mode ? .on : .off
            menu.addItem(choice)
        }
        add(tr("Automatic (by App)"), .automatic)
        menu.addItem(.separator())
        add(tr("Default"), .defaultLayout)
        for profile in model.configuration.profiles { add(profile.name, .profile(profile.id)) }
        return menu
    }

    /// For the profile in use, so it can be tried in a game right away.
    private func makeOutputMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for mode in OutputMode.allCases {
            let choice = item(mode.title, #selector(chooseOutput))
            choice.representedObject = mode
            choice.state = model.outputMode == mode ? .on : .off
            menu.addItem(choice)
        }
        guard model.isGamepad, model.gamepadState == .ready else { return menu }
        menu.addItem(.separator())
        menu.addItem(label(tr("A, B, X and Y")))
        for follows in [false, true] {
            let choice = item(LetterChoice.title(follows), #selector(chooseLetters))
            choice.representedObject = follows
            choice.state = model.followsLetters == follows ? .on : .off
            menu.addItem(choice)
        }
        return menu
    }

    private func item(_ title: String, _ action: Selector?, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func label(_ title: String) -> NSMenuItem {
        let item = item(title, nil)
        item.isEnabled = false
        return item
    }

    /// Menus do not wrap on their own. Finds the breaks of Thai too, which has no spaces.
    private func wrapped(_ text: String) -> NSAttributedString {
        let width = 44
        let result = NSMutableAttributedString(
            string: text, attributes: [.font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize)]
        )
        var start = 0
        while result.length - start > width {
            let rest = NSRange(location: start, length: result.length - start)
            let next = result.lineBreak(before: start + width, within: rest)
            guard next != NSNotFound, next > start else { break }
            result.replaceCharacters(in: NSRange(location: next, length: 0), with: "\n")
            start = next + 1
        }
        return result
    }

    @objc private func toggleConnection() { model.toggleConnection() }
    @objc private func checkForUpdates() { model.updater.checkNow() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func chooseProfile(_ sender: NSMenuItem) {
        guard let mode = sender.representedObject as? ProfileMode else { return }
        model.update { $0.mode = mode }
    }

    @objc private func chooseOutput(_ sender: NSMenuItem) {
        guard let mode = sender.representedObject as? OutputMode else { return }
        model.setOutputMode(mode)
    }

    @objc private func chooseLetters(_ sender: NSMenuItem) {
        guard let follows = sender.representedObject as? Bool else { return }
        model.setFollowsLetters(follows)
    }

    // MARK: Windows

    @objc private func showSetup() {
        if setupWindow == nil {
            setupWindow = makeAssistant(
                tr("Set Up \(AppInfo.name)"), SetupView(model: model) { [weak self] in self?.setupWindow?.close() }
            )
        }
        UserDefaults.standard.set(true, forKey: Self.setupSeenKey)
        bringForward(setupWindow)
    }

    private func makeAssistant(_ title: String, _ content: some View) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: content))
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.title = title
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        return window
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView(model: model) { [weak self] in self?.showSetup() })
            host.sceneBridgingOptions = .all
            let window = NSWindow(
                contentRect: .zero,
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            // The sidebar only reaches up beside the window buttons when there is a toolbar
            window.toolbar = NSToolbar()
            window.toolbarStyle = .unified
            window.title = tr("Settings")
            window.contentViewController = host
            window.setContentSize(NSSize(width: 860, height: 640))
            window.contentMinSize = NSSize(width: 700, height: 460)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("Settings")
            settingsWindow = window
        }
        bringForward(settingsWindow)
    }

    private func bringForward(_ window: NSWindow?) {
        // In the Dock while a window is open, so it can be found again
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        let window = notification.object as? NSWindow
        if window === settingsWindow { settingsWindow = nil }
        if window === setupWindow { setupWindow = nil }
        guard settingsWindow == nil, setupWindow == nil else { return }
        NSApp.setActivationPolicy(.accessory)
        // Gives the focus back to the app behind, so its keys work without a click
        NSApp.hide(nil)
    }

    /// A menu bar app gets no main menu, and without one ⌘W, ⌘V and the like do nothing.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let menu = NSMenu(title: title)
            menu.items = items
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            parent.submenu = menu
            main.addItem(parent)
            return menu
        }
        func standard(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
            NSMenuItem(title: title, action: action, keyEquivalent: key)
        }
        _ = add(AppInfo.name, [
            standard(tr("About \(AppInfo.name)"), #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
            .separator(),
            item(tr("Settings…"), #selector(showSettings), key: ","),
            .separator(),
            standard(tr("Hide \(AppInfo.name)"), #selector(NSApplication.hide(_:)), "h"),
            item(tr("Quit \(AppInfo.name)"), #selector(quit), key: "q"),
        ])
        _ = add(tr("Edit"), [
            standard(tr("Undo"), Selector(("undo:")), "z"),
            standard(tr("Redo"), Selector(("redo:")), "Z"),
            .separator(),
            standard(tr("Cut"), #selector(NSText.cut(_:)), "x"),
            standard(tr("Copy"), #selector(NSText.copy(_:)), "c"),
            standard(tr("Paste"), #selector(NSText.paste(_:)), "v"),
            standard(tr("Select All"), #selector(NSText.selectAll(_:)), "a"),
        ])
        NSApp.windowsMenu = add(tr("Window"), [
            standard(tr("Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m"),
            standard(tr("Close"), #selector(NSWindow.performClose(_:)), "w"),
        ])
        return main
    }
}

extension PowerInfo {
    var summary: String {
        if isCharging { return tr("\(percent)%, charging") }
        return isPluggedIn ? tr("\(percent)%, plugged in") : "\(percent)%"
    }

    var symbol: String {
        if isCharging { return "battery.100percent.bolt" }
        return switch percent {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

extension ControllerLink.Phase {
    var title: String {
        switch self {
        case .idle: tr("Not Connected")
        case .waiting: tr("Waiting for Controller")
        case .searching: tr("Searching…")
        case .connecting: tr("Connecting…")
        case .reconnecting: tr("Reconnecting…")
        case .connected(let name, _): name
        }
    }

    var actionTitle: String {
        switch self {
        case .idle: tr("Connect Controller")
        case .waiting: tr("Stop Waiting")
        case .searching, .connecting, .reconnecting: tr("Cancel")
        case .connected: tr("Disconnect")
        }
    }
}
