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
             "ble": {"input_char": "nope", "address": 12345, "auto_connect": 0, "idle_minutes": -5},
             "gamepad": {"background": 1}}
            """)
        let configuration = parsed.configuration
        #expect(parsed.warnings.count == 11)
        #expect(configuration.defaultLayout.bindings == [.button(.a): .unmapped])
        #expect(configuration.defaultLayout.threshold == 0.9)
        #expect(configuration.dsu == Configuration.DSU())
        #expect(configuration.inputCharacteristic == nil && configuration.controllerAddress == nil)
        #expect(configuration.connectsAutomatically && configuration.idleMinutes == 30 && !configuration.playsInBackground)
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

    @Test func shortcutAndMotionSettings() throws {
        let standard = try parse("{}").configuration
        #expect(standard.nextProfileButton == .c && !standard.sendsMotion)
        #expect(try parse(#"{"shortcuts": {"next_profile": "GL"}}"#).configuration.nextProfileButton == .gl)
        let wrong = try parse(#"{"shortcuts": {"next_profile": "Q"}, "dsu": {"motion": 1}}"#)
        #expect(wrong.warnings.count == 2 && wrong.configuration == standard)
    }

    @Test func outputModes() throws {
        let standard = try parse("{}").configuration
        #expect(standard.cableMode == .controller && !standard.uses(.keys, byCable: true))
        #expect(standard.bluetoothMode == .keys && !standard.uses(.controller, byCable: false))
        let mixed = try parse(#"{"profiles": {"A": {"usb": {"mode": "keys"}}, "B": {}, "C": {"usb": {"mode": "x"}}}}"#)
        #expect(mixed.configuration.profiles.map(\.outputMode) == [.keys, nil, nil] && mixed.warnings.count == 1)
        #expect(mixed.configuration.uses(.keys, byCable: true) && mixed.configuration.uses(.controller, byCable: true))

        let source = mixed.configuration
        let copies = try source.profiles.prefix(2).map {
            try standard.importProfile(source.exportProfile($0), fallbackName: "File").profile
        }
        #expect(copies.map(\.outputMode) == [.keys, nil])
    }

    @Test func aProfileForAGameControllerNeedsNoKeys() throws {
        let json = #"{"name": "Pad", "usb": {"mode": "controller"}, "gamepad": {"follow_letters": true}}"#
        let profile = try Configuration.standard.importProfile(Data(json.utf8), fallbackName: "File").profile
        #expect(profile.outputMode == .controller && profile.followsLetters == true)
        #expect(throws: ConfigurationError.self) {
            try Configuration.standard.importProfile(Data(#"{"usb": {"mode": "keys"}}"#.utf8), fallbackName: "File")
        }
    }

    @Test func gamepadSettings() throws {
        let read = try parse(#"{"ble": {"mode": "controller"}, "gamepad": {"type": "xbox-apple", "follow_letters": true}}"#)
        #expect(read.configuration.bluetoothMode == .controller && read.configuration.gamepad.kind == .xboxApple)
        #expect(read.configuration.gamepad.followsLetters && read.warnings.isEmpty)
        let wrong = try parse(#"{"ble": {"mode": 1}, "gamepad": {"type": "wii", "follow_letters": 1, "gl": "GR", "gr": 2, "rumble": true}}"#)
        let standard = try parse("{}").configuration
        #expect(wrong.warnings.count == 6 && wrong.configuration == standard)
    }

    @Test func modesCycle() throws {
        var configuration = try parse(#"{"profiles": {"A": {}, "B": {}}}"#).configuration
        let expected: [ProfileMode] = [.defaultLayout] + configuration.profiles.map { .profile($0.id) } + [.automatic]
        for mode in expected {
            configuration.mode = configuration.nextMode
            #expect(configuration.mode == mode)
        }
    }

    @Test func sharedProfileDoesNotDependOnTheDefaultLayout() throws {
        let source = try parse(games).configuration
        let data = try source.exportProfile(source.profiles[0])

        let other = try Configuration.standard.importProfile(data, fallbackName: "File")
        #expect(other.warnings.isEmpty)
        #expect(other.profile.name == "Game One" && other.profile.match == source.profiles[0].match)
        #expect(Configuration.standard.resolvedLayout(for: other.profile)
            == source.resolvedLayout(for: source.profiles[0]))
        #expect(try source.importProfile(data, fallbackName: "File").profile.name == "Game One 2")
    }

    @Test func importedFilesAreChecked() throws {
        func read(_ json: String) throws -> Profile {
            try Configuration.standard.importProfile(Data(json.utf8), fallbackName: "File").profile
        }
        #expect(try read(#"{"buttons": {"A": "e"}}"#).name == "File")
        #expect(try read(#"{"name": "Default", "buttons": {"A": "e"}}"#).name == "Default 2")
        for json in ["nope", "[]", "{}", games, #"{"buttons": {"A": "ctrl"}}"#, #"{"match": 1, "buttons": {"A": "e"}}"#] {
            #expect(throws: ConfigurationError.self) { try read(json) }
        }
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

    /// Files from before version 1.2 have no "ble.mode".
    @Test func bluetoothIsAGamepadUnlessKeysWereSetUp() throws {
        #expect(Configuration.standard.bluetoothMode == .controller)
        var store = ConfigurationStore(file: file)
        func mode(_ change: (inout [String: Any]) -> Void) throws -> OutputMode {
            try? FileManager.default.removeItem(at: file)
            try store.save(.standard)
            var json = try object(file)
            var ble = try #require(json["ble"] as? [String: Any])
            ble["mode"] = nil
            json["ble"] = ble
            change(&json)
            try JSONSerialization.data(withJSONObject: json).write(to: file)
            return store.load().configuration.bluetoothMode
        }
        #expect(try mode { _ in } == .controller)
        #expect(try mode { $0["buttons"] = ["A": "j"] } == .keys)
        #expect(try mode { $0["profiles"] = ["G": ["match": ["g"]]] } == .keys)
        #expect(try mode { $0["ble"] = ["mode": "keys"] } == .keys)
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
        configuration.idleMinutes = 0
        configuration.playsInBackground = true
        configuration.sendsMotion = true
        configuration.cableMode = .keys
        configuration.bluetoothMode = .keys
        configuration.gamepad.kind = .dualSense
        configuration.gamepad.followsLetters = true
        configuration.profiles[0].outputMode = .controller
        configuration.profiles[0].followsLetters = false
        configuration.gamepad.backButtons = [.gl: .leftStick, .gr: .rightStick]
        configuration.profiles[0].backButtons = [.gl: .up, .gr: .gr]
        configuration.rumble = .light
        configuration.nextProfileButton = nil
        try store.save(configuration)

        let loaded = store.load().configuration
        #expect(loaded.profiles.map(\.name) == ["Zelda", "Ark"], "order is kept")
        #expect(loaded.profiles.map(\.layout) == configuration.profiles.map(\.layout))
        #expect(loaded.mode == .profile(loaded.profiles[1].id))
        #expect(loaded.dsu == configuration.dsu && loaded.controllerAddress == "abc")
        #expect(loaded.cableMode == .keys && loaded.profiles.map(\.outputMode) == [.controller, nil])
        #expect(loaded.profiles.map { loaded.outputMode(for: $0, byCable: false) } == [.controller, .keys])
        #expect(loaded.uses(.controller, byCable: false) && loaded.gamepad == configuration.gamepad)
        #expect(loaded.profiles.map(\.followsLetters) == [false, nil])
        #expect(loaded.profiles.map { loaded.gamepad(for: $0).followsLetters } == [false, true])
        #expect(loaded.gamepad(for: loaded.profiles[0]).kind == .dualSense)
        #expect(loaded.rumble == .light && loaded.idleMinutes == 0 && loaded.playsInBackground)
        #expect(loaded.gamepad(for: loaded.profiles[0]).backButtons == [.gl: .up, .gr: .gr])
        #expect(loaded.gamepad(for: loaded.profiles[1]).backButtons == [.gl: .leftStick, .gr: .rightStick])
        let shared = try Configuration.standard.importProfile(loaded.exportProfile(loaded.profiles[0]), fallbackName: "File")
        #expect(shared.profile.followsLetters == false && shared.profile.outputMode == .controller)
        #expect(shared.profile.backButtons == [.gl: .up, .gr: .gr])
        // A choice that is taken back leaves the file as well
        configuration.gamepad.backButtons = [:]
        configuration.profiles[0].backButtons = [:]
        configuration.profiles[0].followsLetters = nil
        try store.save(configuration)
        let reset = store.load()
        #expect(reset.configuration.gamepad.backButtons.isEmpty && reset.configuration.profiles[0].backButtons.isEmpty)
        #expect(reset.warnings.isEmpty)
        #expect(!loaded.connectsAutomatically && loaded.sendsMotion && loaded.nextProfileButton == nil)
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
