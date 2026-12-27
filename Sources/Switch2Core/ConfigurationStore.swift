import Foundation

/// Reads and writes mappings.json.
public struct ConfigurationStore {
    public struct LoadResult {
        public var configuration: Configuration
        public var warnings: [String] = []
        /// Set when the file could not be used and the defaults apply instead.
        public var error: String?
        /// Set when the file was just copied from the Python app.
        public var wasImported = false
    }

    public let file: URL
    private let legacyFile: URL?
    private var skippedProfiles: Set<String> = []
    /// The file could not be used, so it is set aside before being replaced.
    private var needsBackup = false

    /// `legacyFile` is copied when `file` does not exist yet, and never changed.
    public init(file: URL, importingFrom legacyFile: URL? = nil) {
        self.file = file
        self.legacyFile = legacyFile
    }

    public mutating func load() -> LoadResult {
        skippedProfiles = []
        needsBackup = false
        var wasImported = false
        do {
            let files = FileManager.default
            if !files.fileExists(atPath: file.path) {
                if let legacyFile, files.fileExists(atPath: legacyFile.path) {
                    try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try files.copyItem(at: legacyFile, to: file)
                    wasImported = true
                } else {
                    try save(.standard)
                }
            }
            let parsed = try Configuration.parse(readObject())
            skippedProfiles = parsed.skippedProfiles
            return LoadResult(
                configuration: parsed.configuration, warnings: parsed.warnings, wasImported: wasImported
            )
        } catch {
            needsBackup = true
            return LoadResult(
                configuration: .standard,
                error: "Could not use \(file.lastPathComponent), so the default layout applies. "
                    + error.localizedDescription,
                wasImported: wasImported
            )
        }
    }

    /// Saves atomically. Entries the app does not know, and profiles it could
    /// not read, stay in the file.
    public mutating func save(_ configuration: Configuration) throws {
        let files = FileManager.default
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var json: Configuration.Object = [:]
        if files.fileExists(atPath: file.path) {
            if !needsBackup, let current = try? readObject() {
                json = current
            } else {
                try backUp()
            }
        }
        configuration.write(into: &json, keepingProfiles: skippedProfiles)
        let data = try JSONSerialization.data(
            withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        try data.write(to: file, options: .atomic)
        needsBackup = false
    }

    private func readObject() throws -> Configuration.Object {
        guard let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? Configuration.Object
        else { throw ConfigurationError("The file must contain a JSON object.") }
        return object
    }

    private func backUp() throws {
        let stamp = Date.now.formatted(.iso8601.timeSeparator(.omitted).dateTimeSeparator(.standard))
        let name = file.deletingPathExtension().lastPathComponent + ".unreadable-\(stamp)-\(UUID().uuidString.prefix(4)).json"
        try FileManager.default.copyItem(at: file, to: file.deletingLastPathComponent().appending(path: name))
    }
}
