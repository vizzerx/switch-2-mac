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
        ForEach(InputGroup.all) { group in
            SettingsSection(group.title) {
                ForEach(group.inputs, id: \.self) { input in
                    BindingRow(model: model, profileID: profileID, input: input)
                        .indexed(input.title, tags: [group.title], id: "\(input.index)")
                }
            }
        }
        SettingsSection("Sticks", footer: "How far a stick has to move before it presses its key.") {
            ThresholdRow(model: model, profileID: profileID)
                .indexed("Stick Threshold", tags: ["sensitivity", "deadzone"])
        }
    }
}

struct InputGroup: Identifiable {
    let title: String
    let inputs: [PadInput]
    var id: String { title }

    static let all = [
        InputGroup(title: "Face Buttons", inputs: [.button(.a), .button(.b), .button(.x), .button(.y)]),
        InputGroup(title: "D-Pad", inputs: [.button(.up), .button(.down), .button(.left), .button(.right)]),
        InputGroup(title: "Shoulders and Triggers", inputs: [.button(.l), .button(.r), .button(.zl), .button(.zr)]),
        InputGroup(title: "Left Stick", inputs: StickDirection.allCases.map { .stick(.left, $0) } + [.button(.leftStick)]),
        InputGroup(title: "Right Stick", inputs: StickDirection.allCases.map { .stick(.right, $0) } + [.button(.rightStick)]),
        InputGroup(title: "System", inputs: [.button(.plus), .button(.minus), .button(.home), .button(.capture), .button(.c)]),
        InputGroup(title: "Back Buttons", inputs: [.button(.gl), .button(.gr)]),
    ]
}

extension PadInput {
    var title: String {
        switch self {
        case .button(let button):
            switch button {
            case .up: "D-Pad Up"
            case .down: "D-Pad Down"
            case .left: "D-Pad Left"
            case .right: "D-Pad Right"
            case .plus: "+"
            case .minus: "−"
            case .home: "Home"
            case .capture: "Capture"
            case .leftStick: "Press Left Stick"
            case .rightStick: "Press Right Stick"
            default: button.rawValue
            }
        case .stick(let side, let direction):
            "\(side == .left ? "Left" : "Right") Stick \(direction.rawValue.capitalized)"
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
                if isInherited { Text("Default").font(.callout).foregroundStyle(.tertiary) }
                Button(action: record) {
                    Text(recorder.input == input ? "Press a key" : key?.label ?? "None")
                        .foregroundStyle(isInherited || key == nil ? .secondary : .primary)
                        .frame(minWidth: 88)
                }
                .accessibilityLabel("Key for \(input.title)")
                .accessibilityValue(key?.label ?? "None")
                Menu("More", systemImage: "ellipsis.circle") {
                    Button("Change Key…", action: record)
                    Button("No Key") { set(KeyBinding.unmapped) }
                    if profileID != nil {
                        Divider()
                        Button("Use Default Layout") { set(nil) }.disabled(isInherited)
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
        LabeledContent("Threshold") {
            HStack {
                Slider(value: value, in: KeyLayout.thresholdRange, step: 0.05)
                    .labelsHidden()
                    .frame(width: 180)
                    .accessibilityLabel("Stick threshold")
                Text(value.wrappedValue, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .frame(width: 40, alignment: .trailing)
                if profileID != nil {
                    Button("Use Default") { model.update { $0.editLayout(profileID) { $0.threshold = nil } } }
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
        SettingsSection("Profile") {
            ProfileNameRow(model: model, profileID: profileID)
                .indexed("Profile Name", tags: ["rename", "delete", "export", "share"])
        }
        SettingsSection("Apps", footer: "The profile is used while one of these apps is in front. "
            + "Bundle IDs, app names and executable names all work.") {
            ProfileAppsRows(model: model, profileID: profileID)
                .indexed("Apps", tags: ["game", "match", "automatic"])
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
                TextField("Name", text: $name)
                    .focused($isFocused)
                    .onSubmit(commit)
                Button("Export…") { model.exportProfile(profileID) }
                    .help("Saves this profile as a file to share")
                Button("Delete…", role: .destructive) { isConfirmingDeletion = true }
            }
            if let problem { Text(problem).font(.callout).foregroundStyle(.red) }
        }
        .onAppear { name = savedName }
        .onChange(of: savedName) { name = savedName }
        .onChange(of: isFocused) { if !isFocused { commit() } }
        .confirmationDialog("Delete the profile “\(savedName)”?", isPresented: $isConfirmingDeletion) {
            Button("Delete", role: .destructive) {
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
                Button("Remove \(name)", systemImage: "minus.circle") {
                    edit { $0.removeAll { $0 == name } }
                }
                .buttonStyle(.borderless)
                .labelStyle(.iconOnly)
            }
        }
        HStack {
            TextField("Add App", text: $typedName, prompt: Text("Name or bundle ID"))
                .onSubmit {
                    add(typedName)
                    typedName = ""
                }
            Menu("Choose") {
                Section("Open Now") {
                    ForEach(runningApps, id: \.processIdentifier) { app in
                        Button(app.localizedName ?? "App") { add(app.profileIdentifiers.first) }
                    }
                }
                Button("Other…") { isChoosingApp = true }
            }
            .fixedSize()
        }
        .fileImporter(isPresented: $isChoosingApp, allowedContentTypes: [.application, .unixExecutable]) { result in
            guard let url = try? result.get() else { return }
            add(Bundle(url: url)?.bundleIdentifier ?? url.deletingPathExtension().lastPathComponent)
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
