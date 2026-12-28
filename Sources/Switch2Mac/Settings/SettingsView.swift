import SettingsKit
import Switch2Core
import SwiftUI

/// The settings hierarchy. SettingsKit indexes it for search; the window is ours.
struct SettingsView: SettingsContainer {
    let model: AppModel
    let showSetup: () -> Void
    @State private var live = LiveInput()
    @State private var recorder = KeyRecorder()
    /// Outlives the pages, which are made anew when the language changes.
    @State private var lastPage: UUID?

    var body: some View {
        SettingsHost(container: self) { SettingsWindow(context: $0, model: model, lastPage: $lastPage) }
            // The index keeps the titles it was made with
            .id(Localization.shared.choice)
            .environment(live)
            .environment(recorder)
            .task(id: model.isConnected) { await live.follow(model) }
            .onDisappear { recorder.cancel() }
    }

    var settingsBody: some SettingsContent {
        SettingsSection {
            SettingsPage(tr("Controller"), systemImage: "gamecontroller.fill") {
                ControllerPage(model: model)
            }
            .settingsID("controller")
            .settingsTags(["bluetooth", "connect", "pair", "test", "sticks"])
            SettingsPage(tr("General"), systemImage: "gearshape.fill") {
                GeneralPage(model: model, showSetup: showSetup)
            }
            .settingsID("general")
            SettingsPage(tr("Emulators"), systemImage: "dot.radiowaves.left.and.right") {
                AnalogOutputPage(model: model)
            }
            .settingsID("analog")
            .settingsTags(["dsu", "analog", "motion", "cemuhook", "emulator", "dolphin", "cemu", "ryujinx"])
        }
        SettingsSection(tr("Profiles")) {
            SettingsPage(tr("Default"), systemImage: "keyboard.fill") {
                LayoutContent(model: model, profileID: nil)
            }
            .settingsID("default")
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
            SettingsPage(tr("About"), systemImage: "info.circle.fill") { AboutPage(model: model) }
                .settingsID("about")
                .settingsTags(["license", "credits", "version"])
        }
    }
}

private struct SettingsWindow: View {
    let context: SettingsPresentationContext
    let model: AppModel
    @Binding var lastPage: UUID?
    /// Name of a profile just added, opened once its page is indexed.
    @State private var newProfile: String?

    var body: some View {
        NavigationSplitView {
            sidebar
                .searchable(text: context.searchText, placement: .sidebar, prompt: tr("Search"))
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 320)
        } detail: {
            if let page = context.selectedGroup.wrappedValue {
                PageView(page: page, title: profile(at: page.id)?.name ?? page.title, context: context).id(page.id)
            }
        }
        .task(id: pages.map(\.id)) { selectPage() }
        .onChange(of: context.selectedGroup.wrappedValue?.id) { _, id in if let id { lastPage = id } }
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
                                PageLabel(
                                    title: profile(at: page.id)?.name ?? page.title,
                                    systemImage: page.systemImage, isActive: isActive(page)
                                ).tag(page.id)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Menu(tr("Add Profile"), systemImage: "plus") {
                    Button(tr("New Profile"), action: addProfile)
                    Button(tr("Import…")) { newProfile = model.importProfiles() ?? newProfile }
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

    /// Marks the layout in use.
    private func isActive(_ page: SettingsNode) -> Bool {
        layouts.contains { $0.id == page.id } && profile(at: page.id)?.id == model.activeProfileID
    }

    /// The profile a page belongs to, by position, as any page may share its title.
    ///
    /// Its name has to come from here: SettingsKit takes pages with the same ID
    /// for equal, so SwiftUI does not draw a page again when only its title changed.
    private func profile(at page: UUID) -> Profile? {
        let profiles = model.configuration.profiles
        guard let index = layouts.firstIndex(where: { $0.id == page }), profiles.indices.contains(index - 1) else { return nil }
        return profiles[index - 1]
    }

    /// The default layout, then the profiles.
    private var layouts: [SettingsNode] {
        context.nodes.first { ($0.children ?? []).contains { $0.systemImage == "keyboard.fill" } }?.children ?? []
    }

    private func addProfile() {
        let name = model.configuration.availableName(tr("New Profile"))
        newProfile = name
        model.update { $0.profiles.append(Profile(name: name)) }
    }

    /// Opens a page just added, or the first one when the selected page is gone.
    private func selectPage() {
        let added = layouts.last { $0.title == newProfile }
        let current = pages.first { $0.id == context.selectedGroup.wrappedValue?.id }
        let fallback = pages.first { $0.id == lastPage } ?? pages.first
        guard let page = added ?? (current == nil ? fallback : nil) else { return }
        newProfile = nil
        context.open(SettingsDestination(pageIDs: [page.id]), style: .split)
    }
}

private struct PageView: View {
    let page: SettingsGroupConfiguration
    let title: String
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
        .navigationTitle(title)
    }
}

private struct PageLabel: View {
    let title: String
    let systemImage: String?
    let isActive: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage ?? "gearshape.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(color.gradient, in: .rect(cornerRadius: 5))
                .accessibilityHidden(true)
            Text(title).lineLimit(1)
            Spacer(minLength: 0)
            if isActive {
                Image(systemName: "checkmark")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .help(tr("Profile in use"))
                    .accessibilityLabel(tr("In use"))
            }
        }
    }

    private var color: Color {
        switch systemImage {
        case "gamecontroller.fill": .red
        case "dot.radiowaves.left.and.right": .blue
        case "keyboard.fill": .indigo
        case "app.fill": .orange
        default: .gray
        }
    }
}
