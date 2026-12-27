import AppKit
import Switch2Core
import UniformTypeIdentifiers

/// Sharing single profiles as JSON files.
extension AppModel {
    func exportProfile(_ id: Profile.ID) {
        guard let profile = configuration.profiles.first(where: { $0.id == id }) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = profile.name.replacing("/", with: "-").replacing(":", with: "-") + ".json"
        panel.message = tr("The file has every key of “\(profile.name)”, including those from the Default layout.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try configuration.exportProfile(profile).write(to: url, options: .atomic)
        } catch {
            Self.alert(tr("Could not export “\(profile.name)”."), error.localizedDescription)
        }
    }

    /// Returns the name of the last profile added, or nil when there is none.
    func importProfiles() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        panel.prompt = tr("Import")
        guard panel.runModal() == .OK else { return nil }
        var added: String?
        var problems: [String] = []
        for url in panel.urls {
            do {
                let (profile, warnings) = try configuration.importProfile(
                    Data(contentsOf: url), fallbackName: url.deletingPathExtension().lastPathComponent
                )
                update { $0.profiles.append(profile) }
                added = profile.name
                problems += warnings.map { "\(profile.name): \($0)" }
            } catch {
                problems.append(tr("\(url.lastPathComponent) was not imported. \(error.localizedDescription)"))
            }
        }
        if !problems.isEmpty { Self.alert(tr("Some things could not be imported."), problems.joined(separator: "\n")) }
        return added
    }

    private static func alert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }
}
