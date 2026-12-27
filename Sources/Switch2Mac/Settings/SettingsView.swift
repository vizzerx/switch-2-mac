import SettingsKit
import Switch2Core
import SwiftUI

/// The settings hierarchy. SettingsKit indexes it for search; the window is ours.
struct SettingsView: SettingsContainer {
    let model: AppModel
    let showSetup: () -> Void
    @State private var live = LiveInput()
    @State private var recorder = KeyRecorder()

    var body: some View {
        SettingsHost(container: self) { SettingsWindow(context: $0, model: model) }
            .environment(live)
            .environment(recorder)
            .task(id: model.isConnected) { await live.follow(model) }
            .onDisappear { recorder.cancel() }
    }

    var settingsBody: some SettingsContent {
        SettingsSection {
            SettingsPage("Controller", systemImage: "gamecontroller.fill") {
                ControllerPage(model: model)
            }
            .settingsTags(["bluetooth", "connect", "pair", "test", "sticks"])
            SettingsPage("General", systemImage: "gearshape.fill") {
                GeneralPage(model: model, showSetup: showSetup)
            }
            SettingsPage("Analog Output", systemImage: "dot.radiowaves.left.and.right") {
                AnalogOutputPage(model: model)
            }
            .settingsTags(["dsu", "cemuhook", "emulator", "dolphin", "cemu", "ryujinx"])
        }
        SettingsSection("Layouts") {
            SettingsPage("Default", systemImage: "keyboard.fill") {
                LayoutContent(model: model, profileID: nil)
            }
            .settingsTags(["mapping", "buttons", "keys"])
            ForEach(model.configuration.profiles) { profile in
                SettingsPage(profile.name, systemImage: "app.fill") {
                    ProfileDetails(model: model, profileID: profile.id)
                    LayoutContent(model: model, profileID: profile.id)
                }
                .settingsID(profile.id.uuidString)
            }
        }
        SettingsSection {
            SettingsPage("About", systemImage: "info.circle.fill") { AboutPage(model: model) }
                .settingsTags(["license", "credits", "version"])
        }
    }
}

private struct SettingsWindow: View {
    let context: SettingsPresentationContext
    let model: AppModel
    /// Name of a profile just added, opened once its page is indexed.
    @State private var newProfile: String?

    var body: some View {
        NavigationSplitView {
            sidebar
                .searchable(text: context.searchText, placement: .sidebar, prompt: "Search")
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 320)
        } detail: {
            if let page = context.selectedGroup.wrappedValue {
                PageView(page: page, context: context).id(page.id)
            }
        }
        .task(id: pages.map(\.id)) { selectPage() }
    }

    private var pages: [SettingsNode] { context.nodes.flatMap { $0.children ?? [] } }

    private var sidebar: some View {
        Group {
            if context.isSearching {
                List { searchResults }
            } else {
                List(selection: selection) {
                    ForEach(context.nodes) { section in
                        Section(section.title) {
                            ForEach(section.children ?? []) { page in
                                PageLabel(node: page, isActive: isActive(page)).tag(page.id)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Menu("Add Profile", systemImage: "plus") {
                    Button("New Profile", action: addProfile)
                    Button("Import…") { newProfile = model.importProfiles() ?? newProfile }
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                Spacer()
            }
            .padding(12)
        }
    }

    @ViewBuilder private var searchResults: some View {
        if context.searchResults.isEmpty {
            ContentUnavailableView.search(text: context.searchText.wrappedValue)
        }
        ForEach(context.searchResults) { result in
            Button {
                context.open(result.destination, style: .split)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(result.entry.searchTitle)
                    let path = result.breadcrumbs.map(\.title).filter { !$0.isEmpty }
                    if !path.isEmpty {
                        Text(path.joined(separator: " › ")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private var selection: Binding<UUID?> {
        Binding {
            context.selectedGroup.wrappedValue?.id
        } set: { id in
            guard let id, id != context.selectedGroup.wrappedValue?.id else { return }
            context.open(SettingsDestination(pageIDs: [id]), style: .split)
        }
    }

    /// Marks the layout in use. A profile may share its name with another page, so the section counts too.
    private func isActive(_ page: SettingsNode) -> Bool {
        page.title == model.activeProfileName && layouts.contains { $0.id == page.id }
    }

    private var layouts: [SettingsNode] { context.nodes.first { $0.title == "Layouts" }?.children ?? [] }

    private func addProfile() {
        let name = model.configuration.availableName("New Profile")
        newProfile = name
        model.update { $0.profiles.append(Profile(name: name)) }
    }

    /// Opens a page just added, or the first one when the selected page is gone.
    private func selectPage() {
        let added = layouts.first { $0.title == newProfile }
        let current = pages.first { $0.id == context.selectedGroup.wrappedValue?.id }
        guard let page = added ?? (current == nil ? pages.first : nil) else { return }
        newProfile = nil
        context.open(SettingsDestination(pageIDs: [page.id]), style: .split)
    }
}

private struct PageView: View {
    let page: SettingsGroupConfiguration
    let context: SettingsPresentationContext

    var body: some View {
        ScrollViewReader { proxy in
            Form { page.content }
                .formStyle(.grouped)
                .task(id: context.revealRequest?.id) {
                    guard let request = context.revealRequest, request.pageID == page.id else { return }
                    await Task.yield()
                    proxy.scrollTo(request.targetID, anchor: .center)
                    context.completeReveal(request)
                }
        }
        .navigationTitle(page.title)
    }
}

private struct PageLabel: View {
    let node: SettingsNode
    let isActive: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: node.systemImage ?? "gearshape.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(color.gradient, in: .rect(cornerRadius: 5))
                .accessibilityHidden(true)
            Text(node.title).lineLimit(1)
            Spacer(minLength: 0)
            if isActive {
                Image(systemName: "checkmark")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .help("Layout in use")
                    .accessibilityLabel("In use")
            }
        }
    }

    private var color: Color {
        switch node.systemImage {
        case "gamecontroller.fill": .red
        case "dot.radiowaves.left.and.right": .blue
        case "keyboard.fill": .indigo
        case "app.fill": .orange
        default: .gray
        }
    }
}
