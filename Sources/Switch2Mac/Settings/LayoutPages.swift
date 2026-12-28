import SettingsKit
import Switch2Core
import SwiftUI
import UniformTypeIdentifiers

/// Every binding of the default layout or of one profile.
struct LayoutContent: SettingsContent {
    let model: AppModel
    let profileID: Profile.ID?

    @SettingsContentBuilder
    var body: some SettingsContent {
        SettingsSection(footer: footer) {
            Group {
                if let profileID {
                    ProfileOutputRow(model: model, profileID: profileID)
                } else {
                    DefaultOutputRow(model: model)
                }
            }
            .indexed(tr("Games See"), tags: ["usb", "cable", "bluetooth", "gamepad", "analog", "keys", "xbox", "keyboard"])
            if showsLetters {
                LettersRow(model: model, profileID: profileID)
                    .indexed(tr("A, B, X and Y"), tags: ["letters", "position", "swap", "confirm"])
                ForEach(Gamepad.backButtons, id: \.self) { button in
                    BackButtonRow(model: model, profileID: profileID, button: button)
                        .indexed(button.rawValue, tags: ["back button", "grip", "paddle", "L3", "R3", tr("Back Buttons")], id: "gamepad-\(button.rawValue)")
                }
            }
            GamepadStatusRow(model: model)
        }
        if showsKeys {
            ForEach(InputGroup.all) { group in
                SettingsSection(group.title) {
                    ForEach(group.inputs, id: \.self) { input in
                        BindingRow(model: model, profileID: profileID, input: input)
                            .indexed(input.title, tags: [group.title], id: "\(input.index)")
                    }
                }
            }
            SettingsSection(tr("Sticks"), footer: tr("How far a stick has to move before it presses its key.")) {
                ThresholdRow(model: model, profileID: profileID)
                    .indexed(tr("Stick Threshold"), tags: ["sensitivity", "deadzone"])
            }
        }
    }

    private var modes: Set<OutputMode> {
        let configuration = model.configuration
        let profile = configuration.profiles.first { $0.id == profileID }
        return [configuration.outputMode(for: profile, byCable: true), configuration.outputMode(for: profile, byCable: false)]
    }
    private var showsLetters: Bool { modes.contains(.controller) }
    /// Profiles take the keys they lack from the default layout, so its keys always show.
    private var showsKeys: Bool { profileID == nil || modes.contains(.keys) }

    private var footer: String {
        let letters = tr("Match position: the lowest button is the lowest one on an Xbox controller, its A. Match letter: A is A, as printed.")
        if !showsKeys {
            return letters + "\n" + tr("This profile presses no keys. Its keys are kept and come back when you choose Keyboard.")
        }
        if !modes.contains(.keys) {
            return letters + "\n" + tr("The keys below are for profiles that use the keyboard.")
        }
        return showsLetters ? letters : tr("As a game controller, the sticks are fully analog. Games that do not recognize it need the keyboard.")
    }
}

struct InputGroup: Identifiable {
    let title: String
    let inputs: [PadInput]
    var id: String { title }

    static var all: [InputGroup] { [
        InputGroup(title: tr("Face Buttons"), inputs: [.button(.a), .button(.b), .button(.x), .button(.y)]),
        InputGroup(title: tr("D-Pad"), inputs: [.button(.up), .button(.down), .button(.left), .button(.right)]),
        InputGroup(title: tr("Shoulders and Triggers"), inputs: [.button(.l), .button(.r), .button(.zl), .button(.zr)]),
        InputGroup(title: tr("Left Stick"), inputs: StickDirection.allCases.map { .stick(.left, $0) } + [.button(.leftStick)]),
        InputGroup(title: tr("Right Stick"), inputs: StickDirection.allCases.map { .stick(.right, $0) } + [.button(.rightStick)]),
        InputGroup(title: tr("System"), inputs: [.button(.plus), .button(.minus), .button(.home), .button(.capture), .button(.c)]),
        InputGroup(title: tr("Back Buttons"), inputs: [.button(.gl), .button(.gr)]),
    ] }
}

extension PadInput {
    var title: String {
        switch self {
        case .button(let button):
            switch button {
            case .up: tr("D-Pad Up")
            case .down: tr("D-Pad Down")
            case .left: tr("D-Pad Left")
            case .right: tr("D-Pad Right")
            case .plus: "+"
            case .minus: "−"
            case .home: "Home"
            case .capture: "Capture"
            case .leftStick: tr("Press Left Stick")
            case .rightStick: tr("Press Right Stick")
            default: button.rawValue
            }
        case .stick(.left, let direction):
            switch direction {
            case .up: tr("Left Stick Up")
            case .down: tr("Left Stick Down")
            case .left: tr("Left Stick Left")
            case .right: tr("Left Stick Right")
            }
        case .stick(.right, let direction):
            switch direction {
            case .up: tr("Right Stick Up")
            case .down: tr("Right Stick Down")
            case .left: tr("Right Stick Left")
            case .right: tr("Right Stick Right")
            }
        }
    }
}

private extension Configuration {
    func layout(_ profileID: Profile.ID?) -> KeyLayout {
        guard let profileID else { return defaultLayout }
        return profiles.first { $0.id == profileID }?.layout ?? KeyLayout()
    }

    mutating func editLayout(_ profileID: Profile.ID?, _ change: (inout KeyLayout) -> Void) {
        if let profileID {
            guard let index = profiles.firstIndex(where: { $0.id == profileID }) else { return }
            change(&profiles[index].layout)
        } else {
            change(&defaultLayout)
        }
    }
}

private struct BindingRow: View {
    let model: AppModel
    let profileID: Profile.ID?
    let input: PadInput
    @Environment(LiveInput.self) private var live
    @Environment(KeyRecorder.self) private var recorder

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                if isInherited { Text(tr("Default")).font(.callout).foregroundStyle(.tertiary) }
                Button(action: record) {
                    Text(recorder.input == input ? tr("Press a key") : key?.label ?? tr("None"))
                        .foregroundStyle(isInherited || key == nil ? .secondary : .primary)
                        .frame(minWidth: 88)
                }
                .accessibilityLabel(tr("Key for \(input.title)"))
                .accessibilityValue(key?.label ?? tr("None"))
                Menu(tr("More"), systemImage: "ellipsis.circle") {
                    Button(tr("Change Key…"), action: record)
                    Button(tr("No Key")) { set(KeyBinding.unmapped) }
                    if profileID != nil {
                        Divider()
                        Button(tr("Use Default")) { set(nil) }.disabled(isInherited)
                    }
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .labelStyle(.iconOnly)
                .fixedSize()
            }
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(live.active.contains(input) ? Color.accentColor : .clear)
                    .stroke(.quaternary)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(input.title)
            }
        }
    }

    private var configuration: Configuration { model.configuration }
    private var isInherited: Bool {
        profileID != nil && configuration.layout(profileID).bindings[input] == nil
    }
    private var key: Key? {
        configuration.layout(profileID).resolved(over: configuration.defaultLayout).key(for: input)
    }

    private func record() {
        if recorder.input == input { return recorder.cancel() }
        recorder.record(input) { set(.key($0)) }
    }

    private func set(_ binding: KeyBinding?) {
        model.update { $0.editLayout(profileID) { $0.bindings[input] = binding } }
    }
}

private struct ThresholdRow: View {
    let model: AppModel
    let profileID: Profile.ID?

    var body: some View {
        LabeledContent(tr("Threshold")) {
            HStack {
                Slider(value: value, in: KeyLayout.thresholdRange, step: 0.05)
                    .labelsHidden()
                    .frame(width: 180)
                    .accessibilityLabel(tr("Stick threshold"))
                Text(value.wrappedValue, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .frame(width: 40, alignment: .trailing)
                if profileID != nil {
                    Button(tr("Use Default")) { model.update { $0.editLayout(profileID) { $0.threshold = nil } } }
                        .disabled(model.configuration.layout(profileID).threshold == nil)
                }
            }
        }
    }

    private var value: Binding<Double> {
        Binding {
            model.configuration.layout(profileID).threshold
                ?? model.configuration.defaultLayout.threshold ?? KeyLayout.defaultThreshold
        } set: { new in
            model.update { $0.editLayout(profileID) { $0.threshold = new } }
        }
    }
}

/// Name, apps and deletion of one profile.
struct ProfileDetails: SettingsContent {
    let model: AppModel
    let profileID: Profile.ID

    @SettingsContentBuilder
    var body: some SettingsContent {
        SettingsSection(tr("Profile")) {
            ProfileNameRow(model: model, profileID: profileID)
                .indexed(tr("Profile Name"), tags: ["rename", "delete", "export", "share"])
        }
        SettingsSection(tr("Apps"), footer: tr("The profile is used while one of these apps is in front. Bundle IDs, app names and executable names all work.")) {
            ProfileAppsRows(model: model, profileID: profileID)
                .indexed(tr("Apps"), tags: ["game", "match", "automatic"])
        }
    }
}

private struct ProfileOutputRow: View {
    let model: AppModel
    let profileID: Profile.ID

    var body: some View {
        Picker(tr("Games see"), selection: mode) {
            Text(tr("Default (\(DefaultOutput(model.configuration).title))")).tag(OutputMode?.none)
            Divider()
            ForEach(OutputMode.allCases, id: \.self) { Text($0.title).tag(OutputMode?.some($0)) }
        }
    }

    private var mode: Binding<OutputMode?> {
        Binding {
            model.configuration.profiles.first { $0.id == profileID }?.outputMode
        } set: { mode in
            model.update { configuration in
                guard let index = configuration.profiles.firstIndex(where: { $0.id == profileID }) else { return }
                configuration.profiles[index].outputMode = mode
            }
            if mode == .controller { model.checkGamepad() }
        }
    }
}

/// What games see without a profile. One choice for both connections, which
/// started out differently before version 1.2.1.
private struct DefaultOutput: Hashable {
    var bluetooth, cable: OutputMode

    static let choices = [
        DefaultOutput(bluetooth: .controller, cable: .controller), DefaultOutput(bluetooth: .keys, cable: .keys),
        DefaultOutput(bluetooth: .keys, cable: .controller),
    ]

    init(bluetooth: OutputMode, cable: OutputMode) {
        self.bluetooth = bluetooth
        self.cable = cable
    }

    init(_ configuration: Configuration) {
        self.init(bluetooth: configuration.bluetoothMode, cable: configuration.cableMode)
    }

    var title: String {
        if bluetooth == cable { return cable.title }
        return cable == .controller ? tr("Game Controller by Cable Only") : tr("Game Controller over Bluetooth Only")
    }
}

private struct DefaultOutputRow: View {
    let model: AppModel

    var body: some View {
        let current = DefaultOutput(model.configuration)
        Picker(tr("Games see"), selection: Binding { current } set: { new in
            model.update {
                $0.bluetoothMode = new.bluetooth
                $0.cableMode = new.cable
            }
            if new.bluetooth == .controller { model.checkGamepad() }
        }) {
            ForEach(DefaultOutput.choices, id: \.self) { Text($0.title).tag($0) }
            // The settings file accepts this one too
            if !DefaultOutput.choices.contains(current) { Text(current.title).tag(current) }
        }
    }
}

enum LetterChoice {
    static func title(_ followsLetters: Bool) -> String {
        followsLetters ? tr("Match letter") : tr("Match position")
    }
}

private struct LettersRow: View {
    let model: AppModel
    let profileID: Profile.ID?

    var body: some View {
        Picker(tr("A, B, X and Y"), selection: choice) {
            if profileID != nil {
                Text(tr("Default (\(LetterChoice.title(model.configuration.gamepad.followsLetters)))")).tag(Bool?.none)
                Divider()
            }
            ForEach([false, true], id: \.self) { Text(LetterChoice.title($0)).tag(Bool?.some($0)) }
        }
    }

    private var choice: Binding<Bool?> {
        Binding {
            guard let profileID else { return model.configuration.gamepad.followsLetters }
            return model.configuration.profiles.first { $0.id == profileID }?.followsLetters
        } set: { new in
            model.update { configuration in
                if let index = configuration.profiles.firstIndex(where: { $0.id == profileID }) {
                    configuration.profiles[index].followsLetters = new
                } else if profileID == nil, let new {
                    configuration.gamepad.followsLetters = new
                }
            }
        }
    }
}

/// What GL or GR is on the game controller, which has no such button.
private struct BackButtonRow: View {
    let model: AppModel
    let profileID: Profile.ID?
    let button: PadButton

    var body: some View {
        Picker(tr("\(button.rawValue) acts as"), selection: choice) {
            if profileID != nil {
                Text(tr("Default (\(title(model.configuration.gamepad.backButtons[button])))")).tag(PadButton?.none)
                Divider()
            }
            // Standing for itself means none
            Text(title(button)).tag(PadButton?.some(button))
            ForEach(Gamepad.backButtonChoices, id: \.self) { Text(title($0)).tag(PadButton?.some($0)) }
        }
    }

    private func title(_ meaning: PadButton?) -> String {
        switch meaning {
        case nil, button: tr("None")
        case .leftStick: PadInput.button(.leftStick).title + " (L3)"
        case .rightStick: PadInput.button(.rightStick).title + " (R3)"
        case let meaning?: PadInput.button(meaning).title
        }
    }

    private var choice: Binding<PadButton?> {
        Binding {
            guard let profileID else { return model.configuration.gamepad.backButtons[button] ?? button }
            return model.configuration.profiles.first { $0.id == profileID }?.backButtons[button]
        } set: { new in
            model.update { configuration in
                if let index = configuration.profiles.firstIndex(where: { $0.id == profileID }) {
                    configuration.profiles[index].backButtons[button] = new
                } else if profileID == nil {
                    configuration.gamepad.backButtons[button] = new == button ? nil : new
                }
            }
        }
    }
}

extension OutputMode {
    var title: String {
        switch self {
        case .controller: tr("Game Controller")
        case .keys: tr("Keyboard")
        }
    }
}

private struct ProfileNameRow: View {
    let model: AppModel
    let profileID: Profile.ID
    @State private var name = ""
    @State private var isConfirmingDeletion = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                TextField(tr("Name"), text: $name)
                    .focused($isFocused)
                    .onSubmit(commit)
                Button(tr("Export…")) { model.exportProfile(profileID) }
                    .help(tr("Saves this profile as a file to share"))
                Button(tr("Delete…"), role: .destructive) { isConfirmingDeletion = true }
            }
            if let problem { Text(problem).font(.callout).foregroundStyle(.red) }
        }
        .onAppear { name = savedName }
        .onChange(of: savedName) { name = savedName }
        .onChange(of: isFocused) { if !isFocused { commit() } }
        .confirmationDialog(tr("Delete the profile “\(savedName)”?"), isPresented: $isConfirmingDeletion) {
            Button(tr("Delete"), role: .destructive) {
                model.update { configuration in
                    configuration.profiles.removeAll { $0.id == profileID }
                    if configuration.mode == .profile(profileID) { configuration.mode = .automatic }
                }
            }
        }
    }

    private var savedName: String {
        model.configuration.profiles.first { $0.id == profileID }?.name ?? ""
    }
    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }
    private var problem: String? {
        trimmed == savedName ? nil : model.configuration.problem(withName: trimmed, for: profileID)
    }

    private func commit() {
        guard problem == nil else { return name = savedName }
        model.update { configuration in
            guard let index = configuration.profiles.firstIndex(where: { $0.id == profileID }) else { return }
            configuration.profiles[index].name = trimmed
        }
    }
}

private struct ProfileAppsRows: View {
    let model: AppModel
    let profileID: Profile.ID
    @State private var typedName = ""
    @State private var isChoosingApp = false

    var body: some View {
        ForEach(match, id: \.self) { name in
            HStack {
                Text(name).textSelection(.enabled)
                Spacer()
                Button(tr("Remove \(name)"), systemImage: "minus.circle") {
                    edit { $0.removeAll { $0 == name } }
                }
                .buttonStyle(.borderless)
                .labelStyle(.iconOnly)
            }
        }
        HStack {
            TextField(tr("Add App"), text: $typedName, prompt: Text(tr("Name or bundle ID")))
                .onSubmit {
                    add(typedName)
                    typedName = ""
                }
            Menu(tr("Choose")) {
                Section(tr("Open Now")) {
                    ForEach(runningApps, id: \.processIdentifier) { app in
                        Button(app.localizedName ?? "App") { add(app.profileIdentifiers.first) }
                    }
                }
                Button(tr("Other…")) { isChoosingApp = true }
            }
            .fixedSize()
        }
        .fileImporter(isPresented: $isChoosingApp, allowedContentTypes: [.application, .unixExecutable]) { result in
            guard let url = try? result.get() else { return }
            let name = url.pathExtension == "app" ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
            add(Bundle(url: url)?.bundleIdentifier ?? name)
        }
    }

    private var match: [String] {
        model.configuration.profiles.first { $0.id == profileID }?.match ?? []
    }

    private var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0 != .current }
            .sorted { ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending }
    }

    private func add(_ name: String?) {
        guard let name = name?.trimmingCharacters(in: .whitespaces), !name.isEmpty, !match.contains(name) else { return }
        edit { $0.append(name) }
    }

    private func edit(_ change: (inout [String]) -> Void) {
        model.update { configuration in
            guard let index = configuration.profiles.firstIndex(where: { $0.id == profileID }) else { return }
            change(&configuration.profiles[index].match)
        }
    }
}
