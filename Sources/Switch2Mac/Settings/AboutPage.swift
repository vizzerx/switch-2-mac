import SettingsKit
import Switch2Core
import SwiftUI

struct AboutPage: SettingsContent {
    let model: AppModel

    @SettingsContentBuilder
    var body: some SettingsContent {
        SettingsSection {
            AppHeader(model: model).indexed(tr("Version"), tags: ["update", "about"])
        }
        SettingsSection(tr("Project")) {
            LinkRow(title: tr("Source Code"), detail: "vizzerx/switch-2-mac", url: AppInfo.repository)
            LinkRow(title: tr("Report a Problem"), detail: "GitHub Issues", url: AppInfo.repository + "/issues")
            LicenseRow(title: tr("License"), detail: "MIT", file: "LICENSE").indexed(tr("License"), tags: ["mit"])
        }
        SettingsSection(tr("Based On")) {
            LinkRow(title: "Switch2 Bridge", detail: "Aurélien Desert, MIT",
                    url: "https://github.com/mlstr0m/switch2bridge-macos")
        }
        SettingsSection(tr("Components")) {
            LicenseRow(title: "Sparkle", detail: tr("Software updates"), file: "Sparkle-LICENSE")
                .indexed("Sparkle", tags: ["credits", "open source"])
            LicenseRow(title: "OpenJoystickDriver", detail: tr("Game Controller"), file: "OpenJoystickDriver-LICENSE")
                .indexed("OpenJoystickDriver", tags: ["credits", "open source"])
            LicenseRow(title: "SettingsKit", detail: tr("Settings structure and search"), file: "SettingsKit-LICENSE")
                .indexed("SettingsKit", tags: ["credits", "open source"])
        }
        SettingsSection(tr("Protocol Research")) {
            LinkRow(title: "switch2_controller_research", detail: "ndeadly",
                    url: "https://github.com/ndeadly/switch2_controller_research")
            LinkRow(title: "switch2bridge-macos fork", detail: "Kenneth Reitz, MIT",
                    url: "https://github.com/kennethreitz/switch2bridge-macos")
            LinkRow(title: "BlueRetro", detail: "darthcloud", url: "https://github.com/darthcloud/BlueRetro")
            LinkRow(title: "cemuhook-protocol", detail: "v1993", url: "https://github.com/v1993/cemuhook-protocol")
            LinkRow(title: "SDL", detail: "Sam Lantinga and contributors, zlib", url: "https://github.com/libsdl-org/SDL")
            LinkRow(title: "Dolphin", detail: tr("Motion axes"), url: "https://github.com/dolphin-emu/dolphin")
        }
        SettingsSection(footer: tr("Not affiliated with or endorsed by Nintendo.")) { EmptyView() }
    }
}

private struct AppHeader: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(AppInfo.name).font(.title2.bold())
                Text(tr("Version \(AppInfo.version)")).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Spacer()
            Button(tr("Check for Updates…"), action: model.updater.checkNow).disabled(!model.updater.isAvailable)
        }
        .padding(.vertical, 4)
    }
}

private struct LinkRow: View {
    let title: String
    let detail: String
    let url: String

    var body: some View {
        LabeledContent(title) { Link(detail, destination: URL(string: url)!) }
    }
}

/// Shows a licence bundled with the app.
private struct LicenseRow: View {
    let title: String
    let detail: String
    let file: String
    @State private var isShown = false

    var body: some View {
        LabeledContent {
            Button(tr("License")) { isShown = true }
        } label: {
            Text(title)
            Text(detail)
        }
        .sheet(isPresented: $isShown) {
            VStack(spacing: 0) {
                ScrollView {
                    Text(text).font(.callout.monospaced()).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                Divider()
                HStack {
                    Spacer()
                    Button(tr("Done")) { isShown = false }.keyboardShortcut(.defaultAction)
                }
                .padding(12)
            }
            .frame(width: 600, height: 460)
        }
    }

    private var text: String {
        Bundle.main.url(forResource: file, withExtension: nil)
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? tr("The license file is missing.")
    }
}
