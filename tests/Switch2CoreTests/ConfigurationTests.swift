import Foundation
import Testing
@testable import Switch2Core

private func key(_ configuration: Configuration, _ profile: Profile?, _ input: PadInput) -> String? {
    configuration.resolvedLayout(for: profile).key(for: input)?.token
}

@Suite struct ConfigurationTests {
    let games = """
        {"buttons": {"A": "z", "B": "x"},
         "sticks": {"threshold": 0.4, "right": {"up": "i", "down": "k"}},
         "profiles": {
           "Game One": {"match": ["com.example.One", " one "], "buttons": {"A": "e", "B": null},
                        "sticks": {"right": {"up": "<up>"}}},
           "Broken": {"match": ["broken"], "buttons": {"A": "not-a-key"}},
           "auto": {"match": ["x"]}}}
        """

    @Test func brokenProfileDoesNotAffectTheOthers() throws {
        let parsed = try parse(games)
        #expect(parsed.configuration.profiles.map(\.name) == ["Game One"])
        #expect(parsed.skippedProfiles == ["Broken", "auto"])
        #expect(parsed.warnings.contains { $0.contains("Broken") })
    }

    @Test func profileOverridesAndInherits() throws {
        let configuration = try parse(games).configuration
        let profile = try #require(configuration.profile(forApp: ["COM.example.one"]))
        #expect(key(configuration, profile, .button(.a)) == "e")
        #expect(key(configuration, profile, .button(.b)) == nil, "null unmaps instead of inheriting")
        #expect(key(configuration, profile, .stick(.right, .up)) == "<up>")
        #expect(key(configuration, profile, .stick(.right, .down)) == "k")
        #expect(configuration.resolvedLayout(for: profile).threshold == 0.4)
    }

    @Test func matching() throws {
        var configuration = try parse(games).configuration
        #expect(configuration.profile(forApp: ["Finder", "One"])?.name == "Game One")
        #expect(configuration.profile(forApp: ["one more"]) == nil, "names match whole")
        #expect(configuration.profile(forApp: [""]) == nil)
        configuration.mode = .profile(configuration.profiles[0].id)
        #expect(configuration.profile(forApp: ["Finder"])?.name == "Game One")
        configuration.mode = .defaultLayout
        #expect(configuration.profile(forApp: ["one"]) == nil)
    }

    @Test func activeProfile() throws {
        #expect(try parse(#"{"active_profile": "Default"}"#).configuration.mode == .defaultLayout)
        let named = try parse(#"{"active_profile": "G", "profiles": {"G": {}}}"#).configuration
        #expect(named.mode == .profile(named.profiles[0].id))
        let unknown = try parse(#"{"active_profile": "Gone"}"#)
        #expect(unknown.configuration.mode == .automatic)
        #expect(unknown.warnings.count == 1)
    }

    @Test func correctedValues() throws {
        let parsed = try parse("""
            {"buttons": {"TYPO": "y", "A": "é"}, "sticks": {"threshold": 5, "left": {"upp": "t"}},
             "dsu": {"enabled": "false", "port": 80},
             "ble": {"input_char": "nope", "address": 12345, "auto_connect": 0}}
            """)
        let configuration = parsed.configuration
        #expect(parsed.warnings.count == 9)
        #expect(configuration.defaultLayout.bindings == [.button(.a): .unmapped])
        #expect(configuration.defaultLayout.threshold == 0.9)
        #expect(configuration.dsu == Configuration.DSU())
        #expect(configuration.inputCharacteristic == nil && configuration.controllerAddress == nil)
        #expect(configuration.connectsAutomatically)
    }

    @Test(arguments: [
        #"{"buttons": []}"#, #"{"buttons": {"A": 3}}"#, #"{"buttons": {"A": "ctrl"}}"#,
        #"{"sticks": {"left": 1}}"#, #"{"sticks": {"threshold": true}}"#, #"{"dsu": {"port": "x"}}"#,
    ])
    func unusableFilesAreRejected(json: String) {
        #expect(throws: ConfigurationError.self) { try parse(json) }
    }

    @Test func networkExposureIsWarnedAbout() throws {
        #expect(try parse(#"{"dsu": {"host": "0.0.0.0"}}"#).warnings.count == 1)
        for host in ["127.0.0.1", "localhost"] {
            #expect(try parse(#"{"dsu": {"host": "\#(host)"}}"#).warnings.isEmpty)
        }
    }

    @Test func bluetoothSettingsAreNormalized() throws {
        let configuration = try parse("""
            {"ble": {"input_char": "7492866C-EC3E-4619-8258-32755FFCC0FA",
                     "address": "  E2C56DB5-DFFB-48D2-B060-D0F5A71096E0 "}}
            """).configuration
        #expect(configuration.inputCharacteristic == "7492866c-ec3e-4619-8258-32755ffcc0fa")
        #expect(configuration.controllerAddress == "e2c56db5-dffb-48d2-b060-d0f5a71096e0")
    }

    @Test func names() throws {
        let configuration = try parse(games).configuration
        #expect(configuration.problem(withName: "Game One", for: nil) != nil)
        #expect(configuration.problem(withName: "Game One", for: configuration.profiles[0].id) == nil)
        #expect(configuration.problem(withName: "Default", for: nil) != nil)
        #expect(configuration.availableName("Game One") == "Game One 2")
    }
}

@Suite struct ConfigurationStoreTests {
    let folder: URL
    var file: URL { folder.appending(path: "New/mappings.json") }
    var legacy: URL { folder.appending(path: "mappings.json") }

    init() throws { folder = try temporaryFolder() }

    private func object(_ url: URL) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    @Test func firstLaunchWritesTheDefaults() {
        var store = ConfigurationStore(file: file, importingFrom: legacy)
        let first = store.load()
        #expect(first.error == nil && !first.wasImported)
        #expect(first.configuration == .standard)
        #expect(store.load().configuration == .standard)
    }

    @Test func importLeavesTheOldFileAlone() throws {
        let old = Data(#"{"buttons": {"A": "j"}, "profiles": {"G": {"match": ["g"]}}}"#.utf8)
        try old.write(to: legacy)
        var store = ConfigurationStore(file: file, importingFrom: legacy)
        var configuration = store.load().configuration
        #expect(configuration.profiles.map(\.name) == ["G"])
        configuration.profiles = []
        try store.save(configuration)
        #expect(try Data(contentsOf: legacy) == old)
        #expect(!store.load().wasImported, "only imported once")
    }

    @Test func savingRoundTrips() throws {
        var store = ConfigurationStore(file: file)
        var configuration = store.load().configuration
        configuration.profiles = ["Zelda", "Ark"].map {
            Profile(name: $0, match: ["app.\($0)"], layout: KeyLayout(bindings: [.button(.a): .unmapped, .stick(.left, .up): .key(Key(code: 99)!)]))
        }
        configuration.mode = .profile(configuration.profiles[1].id)
        configuration.dsu.isEnabled = false
        configuration.controllerAddress = "abc"
        configuration.connectsAutomatically = false
        try store.save(configuration)

        let loaded = store.load().configuration
        #expect(loaded.profiles.map(\.name) == ["Zelda", "Ark"], "order is kept")
        #expect(loaded.profiles.map(\.layout) == configuration.profiles.map(\.layout))
        #expect(loaded.mode == .profile(loaded.profiles[1].id))
        #expect(loaded.dsu == configuration.dsu && loaded.controllerAddress == "abc")
        #expect(!loaded.connectsAutomatically)
        #expect(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path) == ["mappings.json"])
    }

    @Test func savingKeepsWhatTheAppCannotRead() throws {
        try Data(#"{"note": "mine", "profiles": {"Bad": {"buttons": {"A": "??"}}, "Good": {}}}"#.utf8).write(to: legacy)
        var store = ConfigurationStore(file: legacy)
        var configuration = store.load().configuration
        configuration.profiles = []
        try store.save(configuration)
        let saved = try object(legacy)
        #expect(saved["note"] as? String == "mine")
        #expect((saved["profiles"] as? [String: Any])?.keys.sorted() == ["Bad"])
    }

    @Test(arguments: ["{not json", #"{"buttons": {"A": "ctrl"}}"#])
    func unusableFileIsSetAside(contents: String) throws {
        try Data(contents.utf8).write(to: legacy)
        var store = ConfigurationStore(file: legacy)
        let result = store.load()
        #expect(result.error != nil && result.configuration == .standard)
        #expect(try String(contentsOf: legacy, encoding: .utf8) == contents, "loading never writes")

        try store.save(result.configuration)
        #expect(store.load().error == nil)
        let backup = try #require(FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .first { $0.lastPathComponent.contains("unreadable") })
        #expect(try String(contentsOf: backup, encoding: .utf8) == contents)
    }
}
