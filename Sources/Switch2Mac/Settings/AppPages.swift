import SettingsKit
import Switch2Core
import SwiftUI

struct ControllerPage: SettingsContent {
    let model: AppModel

    @SettingsContentBuilder
    var body: some SettingsContent {
        SettingsSection {
            ConnectionRow(model: model).indexed("Connection", tags: ["connect", "disconnect", "status"])
            AutomaticConnectionRow(model: model)
                .indexed("Connect Automatically", tags: ["reconnect", "startup", "launch"])
            PinRow(model: model).indexed("Only Use This Controller", tags: ["pin", "address"])
        }
        SettingsSection("Input Test", footer: "Keys are not sent while this window is in front, "
            + "so you can try the controller here.") {
            InputTest().indexed("Input Test", tags: ["buttons", "sticks", "calibration"])
        }
    }
}

/// Answers a button press that cannot connect the controller.
struct SyncHint: View {
    var body: some View {
        Label("The controller is looking for its console. Hold SYNC to connect it to this Mac.",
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
                        .accessibilityLabel("Battery \(power.summary)")
                }
                if model.phase != .idle, model.phase != .waiting, !model.isConnected { ProgressView().controlSize(.small) }
                Button(model.phase == .idle ? "Connect" : model.phase.actionTitle, action: model.toggleConnection)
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
            model.connectionError == nil ? "Press Connect, then hold the small SYNC button on the controller." : nil
        case .waiting, .searching: "Hold the small SYNC button on the controller until its lights sweep."
        case .connecting, .reconnecting: nil
        case .connected:
            "\(live.reportsPerSecond) reports per second"
                + (model.isCalibrated ? ", sticks calibrated" : "")
        }
    }
}

private struct AutomaticConnectionRow: View {
    let model: AppModel

    var body: some View {
        Toggle(isOn: Binding { model.configuration.connectsAutomatically } set: {
            model.setConnectsAutomatically($0)
        }) {
            Text("Connect automatically")
            Text("Waits for the controller while the app is open. Disconnect stops it until you connect again.")
        }
    }
}

private struct PinRow: View {
    let model: AppModel

    var body: some View {
        Toggle("Only use this controller", isOn: isPinned)
            .disabled(connected == nil && model.configuration.controllerAddress == nil)
            .help("Ignores other Switch 2 controllers nearby")
    }

    private var connected: String? {
        if case .connected(_, let identifier) = model.phase { identifier } else { nil }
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
            Picker("Show as", selection: $style) {
                Text("Controller").tag(Style.controller)
                Text("List").tag(Style.list)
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
            StickView(name: "Left stick", x: live.axes.leftX, y: live.axes.leftY)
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
                        .accessibilityValue(isPressed ? "Pressed" : "Not pressed")
                }
            }
            StickView(name: "Right stick", x: live.axes.rightX, y: live.axes.rightY)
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
            .accessibilityValue("\(Int(x * 100)) by \(Int(y * 100)) percent")
    }
}

struct GeneralPage: SettingsContent {
    let model: AppModel
    let showSetup: () -> Void

    @SettingsContentBuilder
    var body: some SettingsContent {
        SettingsSection(footer: "Automatic switches to a profile while one of its apps is in front.") {
            ProfileModeRow(model: model).indexed("Layout in Use", tags: ["profile", "automatic"])
            ShortcutRow(model: model)
                .indexed("Hold to Switch Profile", tags: ["shortcut", "button", "next", "cycle"])
            LoginRow(model: model).indexed("Open at Login", tags: ["startup", "launch"])
        }
        SettingsSection("Permissions") {
            PermissionRow(
                title: "Accessibility", purpose: "Sends key presses to your games.", access: model.canPostKeys ? .allowed : .denied
            ) { model.requestKeyPermission() }
            .indexed("Accessibility Permission", tags: ["privacy", "keys"])
            PermissionRow(
                title: "Bluetooth", purpose: "Connects to the controller.", access: model.bluetoothAccess
            ) { model.requestBluetooth() }
            .indexed("Bluetooth Permission", tags: ["privacy"])
        }
        SettingsSection {
            LabeledContent("Setup assistant") { Button("Open…", action: showSetup) }
                .indexed("Setup Assistant", tags: ["wizard", "permissions"])
        }
        SettingsSection("Updates") {
            UpdateRow(updater: model.updater).indexed("Check for Updates Automatically", tags: ["sparkle", "version"])
        }
        SettingsSection("Files") {
            FileRows(model: model).indexed("Settings File", tags: ["json", "mappings", "reload", "logs"])
        }
    }
}

private struct ProfileModeRow: View {
    let model: AppModel

    var body: some View {
        Picker("Layout in use", selection: Binding {
            model.configuration.mode
        } set: { mode in
            model.update { $0.mode = mode }
        }) {
            Text("Automatic").tag(ProfileMode.automatic)
            Divider()
            Text(Configuration.defaultLayoutName).tag(ProfileMode.defaultLayout)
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
            Text("Off").tag(PadButton?.none)
            Divider()
            ForEach(choices, id: \.self) { Text(PadInput.button($0).title).tag(PadButton?.some($0)) }
        } label: {
            Text("Hold to switch profile")
            Text("Hold the button for half a second for the next layout. A key set for it is sent when you let go sooner.")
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
            Toggle("Open at login", isOn: Binding { isOn } set: { enabled in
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

private struct UpdateRow: View {
    let updater: Updater
    @State private var isOn = false

    var body: some View {
        Toggle("Check for updates automatically", isOn: $isOn)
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
            case .allowed: Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .denied: Button("Allow…", action: open)
            case .undecided: Button("Allow…", action: open)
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
        LabeledContent("Settings file") {
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([model.configurationFile])
            }
            Button("Reload", action: model.reloadConfiguration).help("Reads changes made in a text editor")
        }
        LabeledContent("Logs") {
            Button("Show in Finder") { NSWorkspace.shared.open(Log.folder) }
        }
    }
}

struct AnalogOutputPage: SettingsContent {
    let model: AppModel

    @SettingsContentBuilder
    var body: some SettingsContent {
        SettingsSection(footer: "Emulators such as Dolphin, Cemu and Ryujinx can read the sticks as true "
            + "analog input through a DSU (cemuhook) client.") {
            DSURows(model: model).indexed("DSU Server", tags: ["cemuhook", "port", "address", "udp"])
        }
        SettingsSection(footer: "Experimental. Uses more of the controller's battery. Leave it off if no game needs it.") {
            MotionRow(model: model).indexed("Motion", tags: ["gyro", "gyroscope", "accelerometer", "tilt"])
        }
    }
}

private struct MotionRow: View {
    let model: AppModel

    var body: some View {
        Toggle(isOn: Binding { model.configuration.sendsMotion } set: { enabled in
            model.update { $0.sendsMotion = enabled }
        }) {
            Text("Send motion")
            Text("Gives emulators the gyroscope and accelerometer.")
        }
        .disabled(!model.configuration.dsu.isEnabled)
        if model.configuration.sendsMotion, model.isConnected {
            LabeledContent("Motion status") {
                switch model.motion {
                case .off: Text("Off")
                case .starting: Text("Starting…")
                case .streaming: Text("Working")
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

    var body: some View {
        Toggle("DSU server", isOn: Binding { model.configuration.dsu.isEnabled } set: { enabled in
            model.update { $0.dsu.isEnabled = enabled }
        })
        TextField("Address", text: $host).onSubmit(commit)
        TextField("Port", value: $port, format: .number.grouping(.never)).onSubmit(commit)
        if !model.configuration.dsu.isLocalOnly {
            Label("Other machines on the network can read the controller.", systemImage: "network")
                .foregroundStyle(.orange)
        }
        LabeledContent("Status") {
            if let error = model.dsuError {
                Text(error).foregroundStyle(.red)
            } else if model.isDSURunning {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let count = model.dsu.clientCount
                    Text(count == 0 ? "Waiting for an emulator" : "\(count) connected")
                }
            } else {
                Text("Off")
            }
        }
        .onAppear(perform: reset)
        .onChange(of: model.configuration.dsu) { reset() }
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
