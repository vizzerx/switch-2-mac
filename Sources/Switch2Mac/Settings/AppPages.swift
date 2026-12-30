import SettingsKit
import Switch2Core
import SwiftUI

struct ControllerPage: SettingsContent {
    let model: AppModel

    @SettingsContentBuilder
    var body: some SettingsContent {
        SettingsSection {
            ConnectionRow(model: model).indexed(tr("Connection"), tags: ["connect", "disconnect", "status"])
            AutomaticConnectionRow(model: model)
                .indexed(tr("Connect Automatically"), tags: ["reconnect", "startup", "launch"])
            IdleRow(model: model)
                .indexed(tr("Disconnect When Not Used"), tags: ["idle", "sleep", "battery", "timer", "turn off"])
            PinRow(model: model).indexed(tr("Only Use This Controller"), tags: ["pin", "address"])
        }
        SettingsSection(tr("Game Controller"), footer: tr("For profiles in which games see a game controller. Games show the button names of this type. Xbox works with most games.")) {
            KindRow(model: model)
                .indexed(tr("Game Controller Type"), tags: ["xbox", "dualsense", "playstation", "gamepad"])
            RumbleRow(model: model)
                .indexed(tr("Rumble"), tags: ["vibration", "haptics", "motor", "force feedback"])
            BackgroundRow(model: model)
                .indexed(tr("Play in the Background"), tags: ["background", "focus", "second screen", "display"])
            GamepadStatusRow(model: model)
        }
        SettingsSection(tr("Input Test"), footer: tr("Keys are not sent while this window is in front, so you can try the controller here.")) {
            InputTest().indexed(tr("Input Test"), tags: ["buttons", "sticks", "calibration"])
        }
    }
}

/// Answers a button press that cannot connect the controller.
struct SyncHint: View {
    var body: some View {
        Label(tr("The controller is looking for its console. Hold SYNC to connect it to this Mac."),
              systemImage: "exclamationmark.circle.fill")
            .font(.callout)
            .foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ConnectionRow: View {
    let model: AppModel
    @Environment(LiveInput.self) private var live

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.phase.title).font(.headline)
                    if let detail { Text(detail).font(.callout).foregroundStyle(.secondary).monospacedDigit() }
                }
                Spacer()
                if let power = model.power {
                    Label(power.summary, systemImage: power.symbol)
                        .foregroundStyle(power.isLow ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                        .accessibilityLabel(tr("Battery \(power.summary)"))
                }
                if model.phase != .idle, model.phase != .waiting, !model.isConnected { ProgressView().controlSize(.small) }
                if !model.isWired {
                    Button(model.phase == .idle ? tr("Connect") : model.phase.actionTitle, action: model.toggleConnection)
                }
            }
            if model.needsSync { SyncHint() }
            if !model.isConnected, let error = model.connectionError {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
        }
    }

    private var detail: String? {
        switch model.phase {
        case .idle:
            model.connectionError == nil ? tr("Press Connect, then hold the small SYNC button on the controller.") : nil
        case .waiting, .searching: tr("Hold the small SYNC button on the controller until its lights sweep.")
        case .connecting, .reconnecting: nil
        case .connected:
            model.isCalibrated ? tr("\(live.reportsPerSecond) reports per second, sticks calibrated")
                : tr("\(live.reportsPerSecond) reports per second")
        }
    }
}

private struct AutomaticConnectionRow: View {
    let model: AppModel

    var body: some View {
        Toggle(isOn: Binding { model.configuration.connectsAutomatically } set: {
            model.setConnectsAutomatically($0)
        }) {
            Text(tr("Connect automatically"))
            Text(tr("Waits for the controller while the app is open. Disconnect stops it until you connect again."))
        }
    }
}

private struct IdleRow: View {
    let model: AppModel

    var body: some View {
        Picker(selection: Binding { model.configuration.idleMinutes } set: { new in
            model.update { $0.idleMinutes = new }
        }) {
            ForEach(choices, id: \.self) { Text(tr("After \($0) minutes")).tag($0) }
            Divider()
            Text(tr("Never")).tag(0)
        } label: {
            Text(tr("Disconnect when not used"))
            Text(tr("Saves the controller's battery. Hold SYNC to connect it again. Only over Bluetooth."))
        }
    }

    /// With the one from the settings file, if it is another.
    private var choices: [Int] {
        Set([5, 10, 15, 30, 60, model.configuration.idleMinutes]).subtracting([0]).sorted()
    }
}

private struct BackgroundRow: View {
    let model: AppModel

    var body: some View {
        Toggle(isOn: Binding { model.configuration.playsInBackground } set: { new in
            model.update { $0.playsInBackground = new }
        }) {
            Text(tr("Play in the background"))
            Text(tr("Keeps the game's profile while you use another app, and lets games built on SDL read the controller there. Open the game again after a change. Other games decide this themselves."))
        }
    }
}

/// Only there when something is to be done.
struct GamepadStatusRow: View {
    let model: AppModel

    var body: some View {
        switch model.gamepadState {
        case .needsPermission:
            LabeledContent {
                Button(tr("Allow…")) { model.showSetup() }
            } label: {
                Text(tr("The game controller needs permission"))
                Text(tr("Allow Accessibility in the setup assistant."))
            }
        case .failed(let reason):
            LabeledContent {
                Button(tr("Try Again")) { model.checkGamepad() }
            } label: {
                Text(tr("Pressing keys instead of a game controller"))
                Text(reason)
            }
        case .off, .starting, .ready: EmptyView()
        }
    }
}

private struct KindRow: View {
    let model: AppModel

    var body: some View {
        Picker(tr("Looks like"), selection: Binding { model.configuration.gamepad.kind } set: { new in
            model.update { $0.gamepad.kind = new }
        }) {
            Text(verbatim: "Xbox").tag(Gamepad.Kind.xbox)
            Text(verbatim: "DualSense").tag(Gamepad.Kind.dualSense)
            // Only from the settings file: Xbox does the same for more games
            if model.configuration.gamepad.kind == .xboxApple { Text(verbatim: "Xbox (Apple)").tag(Gamepad.Kind.xboxApple) }
        }
    }
}

private struct RumbleRow: View {
    let model: AppModel

    var body: some View {
        LabeledContent(tr("Rumble")) {
            HStack {
                Button(tr("Test"), action: model.testRumble)
                    .disabled(!model.canTestRumble)
                    .accessibilityLabel(tr("Test the rumble"))
                Picker(tr("Rumble"), selection: Binding { model.configuration.rumble } set: { new in
                    model.update { $0.rumble = new }
                }) {
                    ForEach(RumbleStrength.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
        }
    }
}

private extension RumbleStrength {
    var title: String {
        switch self {
        case .off: tr("Off")
        case .light: tr("Light")
        case .normal: tr("Normal")
        }
    }
}

private struct PinRow: View {
    let model: AppModel

    var body: some View {
        Toggle(tr("Only use this controller"), isOn: isPinned)
            .disabled(connected == nil && model.configuration.controllerAddress == nil)
            .help(tr("Ignores other Switch 2 controllers nearby"))
    }

    private var connected: String? {
        if !model.isWired, case .connected(_, let identifier) = model.phase { identifier } else { nil }
    }

    private var isPinned: Binding<Bool> {
        Binding { model.configuration.controllerAddress != nil } set: { pin in
            model.update { $0.controllerAddress = pin ? connected : nil }
        }
    }
}

private struct InputTest: View {
    private enum Style: String { case controller, list }
    @AppStorage("inputTestStyle") private var style = Style.controller

    var body: some View {
        VStack(spacing: 12) {
            Picker(tr("Show as"), selection: $style) {
                Text(tr("Controller")).tag(Style.controller)
                Text(tr("List")).tag(Style.list)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            switch style {
            case .controller: ControllerDiagram()
            case .list: ButtonList()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }
}

private struct ButtonList: View {
    @Environment(LiveInput.self) private var live

    /// Three rows of seven, related buttons side by side.
    private static let order: [PadButton] = [
        .zl, .l, .minus, .plus, .r, .zr, .c,
        .up, .down, .left, .right, .home, .capture, .leftStick,
        .a, .b, .x, .y, .gl, .gr, .rightStick,
    ]

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            StickView(name: tr("Left stick"), x: live.axes.leftX, y: live.axes.leftY)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(42), spacing: 6), count: 7), spacing: 6) {
                ForEach(Self.order, id: \.self) { button in
                    let isPressed = live.active.contains(.button(button))
                    Text(button.shortTitle)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 24)
                        .foregroundStyle(isPressed ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .background(
                            isPressed ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary.opacity(0.5)),
                            in: .rect(cornerRadius: 6)
                        )
                        .accessibilityLabel(PadInput.button(button).title)
                        .accessibilityValue(isPressed ? tr("Pressed") : tr("Not pressed"))
                }
            }
            StickView(name: tr("Right stick"), x: live.axes.rightX, y: live.axes.rightY)
        }
    }
}

private extension PadButton {
    var shortTitle: String {
        switch self {
        case .up: "↑"
        case .down: "↓"
        case .left: "←"
        case .right: "→"
        case .minus: "−"
        case .home: "Home"
        case .capture: "Capt"
        default: rawValue
        }
    }
}

private struct StickView: View {
    let name: String
    let x, y: Float

    var body: some View {
        Circle()
            .fill(.quaternary.opacity(0.5))
            .stroke(.quaternary)
            .overlay {
                Circle().fill(.tint).frame(width: 20)
                    .offset(x: CGFloat(x) * 28, y: CGFloat(-y) * 28)
            }
            .frame(width: 84, height: 84)
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityValue(tr("\(Int(x * 100)) by \(Int(y * 100)) percent"))
    }
}

struct GeneralPage: SettingsContent {
    let model: AppModel
    let showSetup: () -> Void

    @SettingsContentBuilder
    var body: some SettingsContent {
        SettingsSection(footer: tr("Automatic switches to a profile while one of its apps is in front.")) {
            ProfileModeRow(model: model).indexed(tr("Profile in Use"), tags: ["profile", "automatic"])
            ShortcutRow(model: model)
                .indexed(tr("Hold to Switch Profile"), tags: ["shortcut", "button", "next", "cycle"])
        }
        SettingsSection {
            LoginRow(model: model).indexed(tr("Open at Login"), tags: ["startup", "launch"])
            UpdateRow(updater: model.updater).indexed(tr("Check for Updates Automatically"), tags: ["sparkle", "version"])
            LanguageRow().indexed(tr("Language"), tags: ["language", "ภาษา", "thai", "english", "ไทย"])
        }
        SettingsSection(tr("Permissions")) {
            PermissionRow(
                title: tr("Accessibility"), purpose: tr("Sends key presses to your games."), access: model.canPostKeys ? .allowed : .denied
            ) { model.requestKeyPermission() }
            .indexed(tr("Accessibility Permission"), tags: ["privacy", "keys"])
            PermissionRow(
                title: tr("Bluetooth"), purpose: tr("Connects to the controller."), access: model.bluetoothAccess
            ) { model.requestBluetooth() }
            .indexed(tr("Bluetooth Permission"), tags: ["privacy"])
            LabeledContent(tr("Setup assistant")) { Button(tr("Open…"), action: showSetup) }
                .indexed(tr("Setup Assistant"), tags: ["wizard", "permissions"])
        }
        SettingsSection(tr("Files")) {
            FileRows(model: model).indexed(tr("Settings File"), tags: ["json", "mappings", "reload", "logs"])
        }
    }
}

private struct ProfileModeRow: View {
    let model: AppModel

    var body: some View {
        Picker(tr("Profile in use"), selection: Binding {
            model.configuration.mode
        } set: { mode in
            model.update { $0.mode = mode }
        }) {
            Text(tr("Automatic")).tag(ProfileMode.automatic)
            Divider()
            Text(tr("Default")).tag(ProfileMode.defaultLayout)
            ForEach(model.configuration.profiles) { Text($0.name).tag(ProfileMode.profile($0.id)) }
        }
    }
}

private struct ShortcutRow: View {
    let model: AppModel
    private static let buttons: [PadButton] = [.c, .gl, .gr, .capture, .home]

    var body: some View {
        Picker(selection: Binding { model.configuration.nextProfileButton } set: { button in
            model.update { $0.nextProfileButton = button }
        }) {
            Text(tr("Off")).tag(PadButton?.none)
            Divider()
            ForEach(choices, id: \.self) { Text(PadInput.button($0).title).tag(PadButton?.some($0)) }
        } label: {
            Text(tr("Hold to switch profile"))
            Text(tr("Hold the button for half a second for the next profile. A key set for it is sent when you let go sooner."))
        }
    }

    /// The settings file accepts any button.
    private var choices: [PadButton] {
        guard let current = model.configuration.nextProfileButton, !Self.buttons.contains(current) else {
            return Self.buttons
        }
        return Self.buttons + [current]
    }
}

private struct LoginRow: View {
    let model: AppModel
    @State private var isOn = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(tr("Open at login"), isOn: Binding { isOn } set: { enabled in
                do {
                    try model.setOpensAtLogin(enabled)
                    error = nil
                } catch {
                    self.error = error.localizedDescription
                }
                isOn = model.opensAtLogin
            })
            if let error { Text(error).font(.callout).foregroundStyle(.red) }
        }
        .onAppear { isOn = model.opensAtLogin }
    }
}

private struct LanguageRow: View {
    var body: some View {
        Picker(tr("Language"), selection: Binding { Localization.shared.choice } set: {
            Localization.shared.choice = $0
        }) {
            Text(tr("Same as macOS")).tag(Localization.Choice.system)
            Divider()
            // Each in its own language, to be found by those who cannot read the current one
            Text(verbatim: "English").tag(Localization.Choice.english)
            Text(verbatim: "ไทย").tag(Localization.Choice.thai)
        }
    }
}

private struct UpdateRow: View {
    let updater: Updater
    @State private var isOn = false

    var body: some View {
        Toggle(tr("Check for updates automatically"), isOn: $isOn)
            .disabled(!updater.isAvailable)
            .onAppear { isOn = updater.checksAutomatically }
            .onChange(of: isOn) { updater.checksAutomatically = isOn }
    }
}

private struct PermissionRow: View {
    let title: String
    let purpose: String
    let access: AppModel.Access
    let open: () -> Void

    var body: some View {
        LabeledContent {
            switch access {
            case .allowed: Label(tr("Allowed"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .denied: Button(tr("Allow…"), action: open)
            case .undecided: Button(tr("Allow…"), action: open)
            }
        } label: {
            Text(title)
            Text(purpose)
        }
    }
}

private struct FileRows: View {
    let model: AppModel

    var body: some View {
        if let issue = model.configurationIssue {
            Label(issue, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
        LabeledContent(tr("Settings file")) {
            Button(tr("Show in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([model.configurationFile])
            }
            Button(tr("Reload"), action: model.reloadConfiguration).help(tr("Reads changes made in a text editor"))
        }
        LabeledContent(tr("Logs")) {
            Button(tr("Show in Finder")) { NSWorkspace.shared.open(Log.folder) }
        }
    }
}

struct AnalogOutputPage: SettingsContent {
    let model: AppModel

    @SettingsContentBuilder
    var body: some SettingsContent {
        SettingsSection(footer: tr("Emulators such as Dolphin and Cemu can read the sticks as true analog input through a DSU (cemuhook) client.")) {
            DSURows(model: model).indexed(tr("DSU Server"), tags: ["cemuhook", "port", "address", "udp"])
        }
        SettingsSection(footer: tr("Experimental. Uses more of the controller's battery. Leave it off if no game needs it.")) {
            MotionRow(model: model).indexed(tr("Motion"), tags: ["gyro", "gyroscope", "accelerometer", "tilt"])
        }
    }
}

private struct MotionRow: View {
    let model: AppModel

    var body: some View {
        Toggle(isOn: Binding { model.configuration.sendsMotion } set: { enabled in
            model.update { $0.sendsMotion = enabled }
        }) {
            Text(tr("Send motion"))
            Text(tr("Gives emulators the gyroscope and accelerometer."))
        }
        .disabled(!model.configuration.dsu.isEnabled)
        if model.configuration.sendsMotion, model.isConnected {
            LabeledContent(tr("Motion status")) {
                switch model.motion {
                case .off: Text(model.isWired ? tr("Only over Bluetooth") : tr("Off"))
                case .starting: Text(tr("Starting…"))
                case .streaming: Text(tr("Working"))
                case .failed(let reason): Text(reason).foregroundStyle(.red)
                }
            }
        }
    }
}

private struct DSURows: View {
    let model: AppModel
    @State private var host = ""
    @State private var port = 0
    @FocusState private var isFocused: Bool

    var body: some View {
        Toggle(tr("DSU server"), isOn: Binding { model.configuration.dsu.isEnabled } set: { enabled in
            model.update { $0.dsu.isEnabled = enabled }
        })
        TextField(tr("Address"), text: $host).focused($isFocused).onSubmit(commit)
        TextField(tr("Port"), value: $port, format: .number.grouping(.never))
            .focused($isFocused).onSubmit(commit)
        if !model.configuration.dsu.isLocalOnly {
            Label(tr("Other machines on the network can read the controller."), systemImage: "network")
                .foregroundStyle(.orange)
        }
        LabeledContent(tr("Status")) {
            if let error = model.dsuError {
                Text(error).foregroundStyle(.red)
            } else if model.isDSURunning {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let count = model.dsu.clientCount
                    Text(count == 0 ? tr("Waiting for an emulator") : tr("\(count) connected"))
                }
            } else {
                Text(tr("Off"))
            }
        }
        .onAppear(perform: reset)
        .onChange(of: model.configuration.dsu) { reset() }
        .onChange(of: isFocused) { if !isFocused { commit() } }
    }

    private func reset() {
        host = model.configuration.dsu.host
        port = Int(model.configuration.dsu.port)
    }

    private func commit() {
        guard Configuration.DSU.portRange.contains(port) else { return reset() }
        model.update {
            $0.dsu.host = host.trimmingCharacters(in: .whitespaces)
            $0.dsu.port = UInt16(port)
        }
    }
}
