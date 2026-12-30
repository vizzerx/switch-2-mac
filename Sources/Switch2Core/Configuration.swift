import Foundation

/// A layout that takes over while one of its apps is in front.
public struct Profile: Identifiable, Equatable, Sendable {
    /// Identity for this run of the app; the file identifies profiles by name.
    public let id: UUID
    public var name: String
    /// Bundle IDs, app names or executable names.
    public var match: [String]
    public var layout: KeyLayout
    /// By cable and over Bluetooth. Nil follows the settings for every app.
    public var outputMode: OutputMode?
    /// How A, B, X and Y reach a game that sees a game controller. Nil follows the setting for every app.
    public var followsLetters: Bool?
    /// The button that GL or GR stands for in such a game, or itself for none.
    /// One that is missing follows the setting for every app.
    public var backButtons: [PadButton: PadButton]

    public init(
        id: UUID = UUID(), name: String, match: [String] = [], layout: KeyLayout = KeyLayout(),
        outputMode: OutputMode? = nil, followsLetters: Bool? = nil,
        backButtons: [PadButton: PadButton] = [:]
    ) {
        self.id = id
        self.name = name
        self.match = match
        self.layout = layout
        self.outputMode = outputMode
        self.followsLetters = followsLetters
        self.backButtons = backButtons
    }

    /// Whole names only, ignoring case.
    func matches(_ appIdentifiers: [String]) -> Bool {
        let wanted = Set(match.map(Self.normalized)).subtracting([""])
        return appIdentifiers.contains { wanted.contains(Self.normalized($0)) }
    }

    private static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespaces).folding(options: .caseInsensitive, locale: nil)
    }
}

/// How the layout in use is picked.
public enum ProfileMode: Hashable, Sendable {
    /// Follow the frontmost app.
    case automatic
    /// Always the default layout.
    case defaultLayout
    case profile(Profile.ID)
}

public struct ConfigurationError: LocalizedError, Equatable {
    public let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// The contents of mappings.json, in the format the Python Switch2 Bridge uses.
public struct Configuration: Equatable, Sendable {
    public struct DSU: Equatable, Sendable {
        public static let defaultPort: UInt16 = 26760
        public static let portRange: ClosedRange<Int> = 1024...65535

        public var isEnabled = true
        public var host = "127.0.0.1"
        public var port = defaultPort

        /// Whether only this Mac can reach the server.
        public var isLocalOnly: Bool { host == "localhost" || host.hasPrefix("127.") }
    }

    public var defaultLayout: KeyLayout
    public var profiles: [Profile] = []
    public var mode = ProfileMode.automatic
    public var dsu = DSU()
    /// Lowercase UUID of the input characteristic, or nil to detect it.
    public var inputCharacteristic: String?
    /// Lowercase CoreBluetooth identifier of the only controller to use, or nil for any.
    public var controllerAddress: String?
    /// Whether to wait for the controller all the time instead of on request.
    public var connectsAutomatically = true
    /// Minutes without input after which Bluetooth disconnects, so the controller turns off. 0 for never.
    public var idleMinutes = 30
    public static let idleRange = 0...1440
    /// Whether DSU clients get the gyroscope and accelerometer.
    public var sendsMotion = false
    /// For the default layout and every profile without a choice of its own.
    public var cableMode = OutputMode.controller
    /// The same over Bluetooth.
    public var bluetoothMode = OutputMode.controller
    public var gamepad = Gamepad()
    public var rumble = RumbleStrength.normal
    /// Whether games go on with the controller while another app is in front.
    public var playsInBackground = false

    public func outputMode(for profile: Profile?, byCable: Bool) -> OutputMode {
        profile?.outputMode ?? (byCable ? cableMode : bluetoothMode)
    }

    /// The type is the same everywhere: another one means a new gamepad, and games may miss the change.
    public func gamepad(for profile: Profile?) -> Gamepad {
        var gamepad = gamepad
        if let follows = profile?.followsLetters { gamepad.followsLetters = follows }
        if let profile { gamepad.backButtons.merge(profile.backButtons) { $1 } }
        return gamepad
    }

    /// Whether the controller has this role in any app.
    public func uses(_ mode: OutputMode, byCable: Bool) -> Bool {
        (byCable ? cableMode : bluetoothMode) == mode || profiles.contains { $0.outputMode == mode }
    }

    /// Held to switch to the next profile, or nil for no shortcut.
    public var nextProfileButton: PadButton? = .c

    static let automaticName = "auto"
    public static let defaultLayoutName = "Default"

    public static let standard: Configuration = {
        let buttons: [PadButton: String] = [
            .a: "z", .b: "x", .x: "c", .y: "v", .l: "q", .r: "e", .zl: "1", .zr: "3",
            .plus: "p", .minus: "m", .home: "h", .capture: "o", .leftStick: "f", .rightStick: "g",
            .gl: "9", .gr: "0", .up: "<up>", .down: "<down>", .left: "<left>", .right: "<right>",
        ]
        let left: [StickDirection: String] = [.up: "w", .down: "s", .left: "a", .right: "d"]
        let right: [StickDirection: String] = [.up: "i", .down: "k", .left: "j", .right: "l"]
        var layout = KeyLayout(threshold: KeyLayout.defaultThreshold)
        for input in PadInput.allCases {
            let token = switch input {
            case .button(let button): buttons[button]
            case .stick(.left, let direction): left[direction]
            case .stick(.right, let direction): right[direction]
            }
            layout.bindings[input] = token.flatMap(Key.init(token:)).map(KeyBinding.key) ?? KeyBinding.unmapped
        }
        return Configuration(defaultLayout: layout)
    }()

    // MARK: Profile selection

    /// The profile to use for the frontmost app, nil meaning the default layout.
    public func profile(forApp appIdentifiers: [String]) -> Profile? {
        switch mode {
        case .automatic: profiles.first { $0.matches(appIdentifiers) }
        case .defaultLayout: nil
        case .profile(let id): profiles.first { $0.id == id }
        }
    }

    /// The mode after the current one: automatic, default, each profile, and around again.
    public var nextMode: ProfileMode {
        let modes = [.automatic, .defaultLayout] + profiles.map { ProfileMode.profile($0.id) }
        let current = modes.firstIndex(of: mode) ?? modes.count - 1
        return modes[(current + 1) % modes.count]
    }

    public func resolvedLayout(for profile: Profile?) -> ResolvedLayout {
        profile?.layout.resolved(over: defaultLayout) ?? defaultLayout.resolved()
    }

    /// Why `name` cannot be used for a profile, or nil when it can.
    public func problem(withName name: String, for id: Profile.ID?) -> String? {
        if name.isEmpty { return tr("Enter a name.") }
        if name == Self.automaticName || name == Self.defaultLayoutName { return tr("“\(name)” is reserved.") }
        if profiles.contains(where: { $0.name == name && $0.id != id }) {
            return tr("Another profile is called “\(name)”.")
        }
        return nil
    }

    /// `base`, or `base 2`, `base 3`… when taken.
    public func availableName(_ base: String) -> String {
        if problem(withName: base, for: nil) == nil { return base }
        return (2...).lazy.map { "\(base) \($0)" }.first { problem(withName: $0, for: nil) == nil }!
    }
}

// MARK: - JSON

/// A configuration read from JSON, with what had to be corrected or skipped.
public struct ParsedConfiguration {
    public var configuration: Configuration
    public var warnings: [String] = []
    /// Names of broken profiles. They stay in the file when it is saved.
    public var skippedProfiles: Set<String> = []
}

extension Configuration {
    typealias Object = [String: Any]

    /// Throws only when the default layout or a section is unusable. A broken
    /// profile is skipped with a warning so the others keep working.
    static func parse(_ json: Object) throws -> ParsedConfiguration {
        var warnings: [String] = []
        var result = ParsedConfiguration(
            configuration: Configuration(defaultLayout: try layout(from: json, isBase: true, warnings: &warnings))
        )

        let dsu = try object("dsu", in: json)
        if let enabled = dsu["enabled"] {
            if let enabled = boolean(enabled) {
                result.configuration.dsu.isEnabled = enabled
            } else {
                warnings.append(tr("“dsu.enabled” must be true or false; using true."))
            }
        }
        if let host = dsu["host"] as? String { result.configuration.dsu.host = host }
        if !result.configuration.dsu.isLocalOnly {
            warnings.append(tr("The DSU server listens on \(result.configuration.dsu.host), so other machines on the network can read the controller. Use 127.0.0.1 unless you want that."))
        }
        if let value = dsu["port"] {
            guard let port = number(value) else { throw ConfigurationError(tr("“dsu.port” must be a number.")) }
            if DSU.portRange.contains(Int(clamping: Int64(port.rounded()))) {
                result.configuration.dsu.port = UInt16(port.rounded())
            } else {
                warnings.append(tr("DSU port \(String(describing: value)) is out of range; using \(String(DSU.defaultPort))."))
            }
        }

        if let motion = dsu["motion"] {
            if let motion = boolean(motion) {
                result.configuration.sendsMotion = motion
            } else {
                warnings.append(tr("“dsu.motion” must be true or false; using false."))
            }
        }

        switch try object("shortcuts", in: json)["next_profile"] {
        case nil: break
        case is NSNull: result.configuration.nextProfileButton = nil
        case let value:
            if let button = (value as? String).flatMap(PadButton.init) {
                result.configuration.nextProfileButton = button
            } else {
                warnings.append(tr("“shortcuts.next_profile” must be a button name or null; using C."))
            }
        }

        let ble = try object("ble", in: json)
        result.configuration.inputCharacteristic = text("ble.input_char", ble["input_char"], &warnings)
        if let uuid = result.configuration.inputCharacteristic, UUID(uuidString: uuid) == nil {
            warnings.append(tr("“ble.input_char” is not a 128-bit UUID; ignoring “\(uuid)”."))
            result.configuration.inputCharacteristic = nil
        }
        result.configuration.controllerAddress = text("ble.address", ble["address"], &warnings)
        if let automatic = ble["auto_connect"] {
            if let automatic = boolean(automatic) {
                result.configuration.connectsAutomatically = automatic
            } else {
                warnings.append(tr("“ble.auto_connect” must be true or false; using true."))
            }
        }
        if let value = ble["idle_minutes"] {
            if let minutes = number(value), idleRange.contains(Int(minutes)) {
                result.configuration.idleMinutes = Int(minutes)
            } else {
                warnings.append(tr("“ble.idle_minutes” must be a number from 0 to 1440; using 30."))
            }
        }

        result.configuration.cableMode = try outputMode("usb", in: json, &warnings) ?? .controller
        // Files from before there was a choice pressed keys. Keep that for those who set some up.
        let hasOwnKeys = result.configuration.defaultLayout != standard.defaultLayout
            || (json["profiles"] as? Object)?.isEmpty == false
        result.configuration.bluetoothMode = try outputMode("ble", in: json, &warnings) ?? (hasOwnKeys ? .keys : .controller)
        let gamepad = try object("gamepad", in: json)
        if let value = gamepad["type"] {
            if let kind = (value as? String).flatMap(Gamepad.Kind.init) {
                result.configuration.gamepad.kind = kind
            } else {
                warnings.append(tr("“gamepad.type” must be “xbox”, “xbox-apple” or “dualsense”; using “xbox”."))
            }
        }
        result.configuration.gamepad.followsLetters = try followsLetters(in: json, &warnings) ?? false
        result.configuration.gamepad.backButtons = try backButtons(in: json, &warnings)
        if let value = gamepad["rumble"] {
            if let strength = (value as? String).flatMap(RumbleStrength.init) {
                result.configuration.rumble = strength
            } else {
                warnings.append(tr("“gamepad.rumble” must be “off”, “light” or “normal”; using “normal”."))
            }
        }
        if let value = gamepad["background"] {
            if let plays = boolean(value) {
                result.configuration.playsInBackground = plays
            } else {
                warnings.append(tr("“gamepad.background” must be true or false; using false."))
            }
        }

        if let profiles = json["profiles"] {
            if let profiles = profiles as? Object {
                parseProfiles(profiles, order: json["profile_order"] as? [String] ?? [], &result, &warnings)
            } else {
                warnings.append(tr("“profiles” must be an object; ignoring it."))
            }
        }

        switch json["active_profile"] {
        case nil, automaticName as String: break
        case defaultLayoutName as String: result.configuration.mode = .defaultLayout
        case let name:
            if let profile = result.configuration.profiles.first(where: { $0.name == name as? String }) {
                result.configuration.mode = .profile(profile.id)
            } else {
                warnings.append(tr("Unknown active profile; following the frontmost app."))
            }
        }
        result.warnings = warnings
        return result
    }

    private static func parseProfiles(
        _ profiles: Object, order: [String], _ result: inout ParsedConfiguration, _ warnings: inout [String]
    ) {
        // JSONSerialization loses the order of the file, so it is stored apart
        let listed = order.filter { profiles[$0] != nil }
        let names = listed + profiles.keys.filter { !listed.contains($0) }.sorted()
        for name in names {
            do {
                if let problem = result.configuration.problem(withName: name, for: nil) {
                    throw ConfigurationError(problem)
                }
                guard let json = profiles[name] as? Object else {
                    throw ConfigurationError(tr("It must be an object."))
                }
                guard let match = (json["match"] ?? [String]()) as? [String] else {
                    throw ConfigurationError(tr("“match” must be a list of app names or bundle IDs."))
                }
                var layoutWarnings: [String] = []
                let layout = try layout(from: json, isBase: false, warnings: &layoutWarnings)
                let outputMode = try outputMode("usb", in: json, &layoutWarnings)
                let follows = try followsLetters(in: json, &layoutWarnings)
                let backButtons = try backButtons(in: json, &layoutWarnings)
                warnings += layoutWarnings.map { tr("Profile \(name): \($0)") }
                result.configuration.profiles.append(Profile(
                    name: name, match: match, layout: layout, outputMode: outputMode, followsLetters: follows,
                    backButtons: backButtons
                ))
            } catch {
                warnings.append(tr("Profile \(name) was ignored. \(error.localizedDescription)"))
                result.skippedProfiles.insert(name)
            }
        }
    }

    /// Profiles have one mode for both connections, under "usb" since version 1.1.
    private static func outputMode(
        _ connection: String, in json: Object, _ warnings: inout [String]
    ) throws -> OutputMode? {
        guard let value = try object(connection, in: json)["mode"] else { return nil }
        let mode = (value as? String).flatMap(OutputMode.init)
        if mode == nil { warnings.append(tr("“\(connection).mode” must be “controller” or “keys”; ignoring it.")) }
        return mode
    }

    private static func followsLetters(in json: Object, _ warnings: inout [String]) throws -> Bool? {
        guard let value = try object("gamepad", in: json)["follow_letters"] else { return nil }
        let follows = boolean(value)
        if follows == nil { warnings.append(tr("“gamepad.follow_letters” must be true or false; ignoring it.")) }
        return follows
    }

    private static func backButtons(in json: Object, _ warnings: inout [String]) throws -> [PadButton: PadButton] {
        let json = try object("gamepad", in: json)
        var result: [PadButton: PadButton] = [:]
        for button in Gamepad.backButtons {
            let name = button.rawValue.lowercased()
            guard let value = json[name] else { continue }
            if value as? String == noButton {
                result[button] = button
            } else if let meaning = (value as? String).flatMap(PadButton.init), Gamepad.backButtonChoices.contains(meaning) {
                result[button] = meaning
            } else {
                warnings.append(tr("“gamepad.\(name)” must be a button such as “LS”, or “none”; ignoring it."))
            }
        }
        return result
    }

    private static let noButton = "none"

    private static func json(for backButtons: [PadButton: PadButton]) -> Object {
        Dictionary(uniqueKeysWithValues: backButtons.map { ($0.rawValue.lowercased(), $0 == $1 ? noButton : $1.rawValue) })
    }

    /// The part of a profile under "gamepad", or nil without a choice of its own.
    private static func gamepadJSON(for profile: Profile) -> Object? {
        var json = json(for: profile.backButtons)
        if let follows = profile.followsLetters { json["follow_letters"] = follows }
        return json.isEmpty ? nil : json
    }

    private static func layout(from json: Object, isBase: Bool, warnings: inout [String]) throws -> KeyLayout {
        var layout = KeyLayout()
        func read(_ values: Object, _ input: (String) -> PadInput?) throws {
            for (name, value) in values.sorted(by: { $0.key < $1.key }) {
                guard let input = input(name) else {
                    warnings.append(tr("Unknown input “\(name)” was ignored."))
                    continue
                }
                layout.bindings[input] = try binding(value, warnings: &warnings)
            }
        }

        try read(object("buttons", in: json)) { PadButton(rawValue: $0).map(PadInput.button) }
        let sticks = try object("sticks", in: json)
        for side in StickSide.allCases {
            try read(object(side.rawValue, in: sticks)) {
                StickDirection(rawValue: $0).map { .stick(side, $0) }
            }
        }
        if let value = sticks["threshold"] {
            guard let threshold = number(value) else {
                throw ConfigurationError(tr("“sticks.threshold” must be a number."))
            }
            let range = KeyLayout.thresholdRange
            let clamped = min(max(threshold, range.lowerBound), range.upperBound)
            if clamped != threshold {
                warnings.append(tr("Stick threshold \(String(threshold)) is out of range; using \(String(clamped))."))
            }
            layout.threshold = clamped
        } else if isBase {
            layout.threshold = KeyLayout.defaultThreshold
        }
        return layout
    }

    private static func binding(_ value: Any, warnings: inout [String]) throws -> KeyBinding {
        if value is NSNull { return .unmapped }
        guard let token = value as? String else {
            throw ConfigurationError(tr("A key must be text or null, not \(String(describing: value))."))
        }
        if token == "<none>" { return .unmapped }
        if let key = Key(token: token) { return .key(key) }
        if token.count == 1 {
            warnings.append(tr("“\(token)” is not on an ANSI keyboard, so its input is unmapped."))
            return .unmapped
        }
        throw ConfigurationError(tr("Unknown key “\(token)”."))
    }

    private static func object(_ name: String, in json: Object) throws -> Object {
        guard let value = json[name] else { return [:] }
        guard let object = value as? Object else { throw ConfigurationError(tr("“\(name)” must be an object.")) }
        return object
    }

    private static func boolean(_ value: Any) -> Bool? {
        // NSNumber bridges 1 to true, which would hide a mistake
        guard CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID() else { return nil }
        return value as? Bool
    }

    private static func number(_ value: Any) -> Double? {
        guard boolean(value) == nil else { return nil }
        let number = (value as? Double) ?? (value as? String).flatMap(Double.init)
        return number.flatMap { $0.isFinite && abs($0) < 1e9 ? $0 : nil }
    }

    private static func text(_ name: String, _ value: Any?, _ warnings: inout [String]) -> String? {
        guard let value, !(value is NSNull) else { return nil }
        guard let string = value as? String else {
            warnings.append(tr("“\(name)” must be text or null; ignoring it."))
            return nil
        }
        let trimmed = string.trimmingCharacters(in: .whitespaces).lowercased()
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: Writing

    /// Writes this configuration over `json`, keeping what the app does not know.
    func write(into json: inout Object, keepingProfiles skipped: Set<String>) {
        json["version"] = json["version"] ?? 1
        json.merge(Self.json(for: defaultLayout)) { $1 }

        var dsuJSON = json["dsu"] as? Object ?? [:]
        dsuJSON["enabled"] = dsu.isEnabled
        dsuJSON["host"] = dsu.host
        dsuJSON["port"] = Int(dsu.port)
        dsuJSON["motion"] = sendsMotion
        json["dsu"] = dsuJSON

        var shortcuts = json["shortcuts"] as? Object ?? [:]
        shortcuts["next_profile"] = nextProfileButton?.rawValue ?? NSNull()
        json["shortcuts"] = shortcuts

        var ble = json["ble"] as? Object ?? [:]
        ble["input_char"] = inputCharacteristic ?? NSNull()
        ble["address"] = controllerAddress ?? NSNull()
        ble["auto_connect"] = connectsAutomatically
        ble["idle_minutes"] = idleMinutes
        ble["mode"] = bluetoothMode.rawValue
        json["ble"] = ble

        var usb = json["usb"] as? Object ?? [:]
        usb["mode"] = cableMode.rawValue
        json["usb"] = usb

        var gamepadJSON = json["gamepad"] as? Object ?? [:]
        gamepadJSON["type"] = gamepad.kind.rawValue
        gamepadJSON["follow_letters"] = gamepad.followsLetters
        gamepadJSON["rumble"] = rumble.rawValue
        gamepadJSON["background"] = playsInBackground
        for button in Gamepad.backButtons { gamepadJSON[button.rawValue.lowercased()] = nil }
        gamepadJSON.merge(Self.json(for: gamepad.backButtons)) { $1 }
        json["gamepad"] = gamepadJSON

        var profilesJSON = (json["profiles"] as? Object ?? [:]).filter { skipped.contains($0.key) }
        for profile in profiles {
            var entry = Self.json(for: profile.layout)
            entry["match"] = profile.match
            if let mode = profile.outputMode { entry["usb"] = ["mode": mode.rawValue] }
            entry["gamepad"] = Self.gamepadJSON(for: profile)
            profilesJSON[profile.name] = entry
        }
        json["profiles"] = profilesJSON
        json["profile_order"] = profiles.map(\.name)
        json["active_profile"] = switch mode {
        case .automatic: Self.automaticName
        case .defaultLayout: Self.defaultLayoutName
        case .profile(let id): profiles.first { $0.id == id }?.name ?? Self.automaticName
        }
    }

    // MARK: Profile files

    /// One profile as a file to share. It holds every key, also those that come
    /// from the default layout, because the reader's default may differ.
    public func exportProfile(_ profile: Profile) throws -> Data {
        var layout = KeyLayout(
            threshold: profile.layout.threshold ?? defaultLayout.threshold ?? KeyLayout.defaultThreshold
        )
        let resolved = resolvedLayout(for: profile)
        for input in PadInput.allCases {
            layout.bindings[input] = resolved.key(for: input).map(KeyBinding.key) ?? KeyBinding.unmapped
        }
        var json = Self.json(for: layout)
        json["name"] = profile.name
        json["match"] = profile.match
        if let mode = profile.outputMode { json["usb"] = ["mode": mode.rawValue] }
        json["gamepad"] = Self.gamepadJSON(for: profile)
        return try JSONSerialization.data(
            withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
    }

    /// Reads a file made by `exportProfile`, under a name that is still free.
    /// `fallbackName` is for files without one.
    public func importProfile(_ data: Data, fallbackName: String) throws -> (profile: Profile, warnings: [String]) {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? Object else {
            throw ConfigurationError(tr("This is not a profile file."))
        }
        guard json["profiles"] == nil else {
            throw ConfigurationError(tr("This is a whole settings file, not a single profile."))
        }
        guard let match = (json["match"] ?? [String]()) as? [String] else {
            throw ConfigurationError(tr("“match” must be a list of app names or bundle IDs."))
        }
        var warnings: [String] = []
        let layout = try Self.layout(from: json, isBase: false, warnings: &warnings)
        let outputMode = try Self.outputMode("usb", in: json, &warnings)
        let follows = try Self.followsLetters(in: json, &warnings)
        let backButtons = try Self.backButtons(in: json, &warnings)
        // A profile in which games see a game controller needs none
        guard !layout.bindings.isEmpty || outputMode == .controller else { throw ConfigurationError(tr("The file has no keys in it.")) }
        let name = [json["name"] as? String ?? "", fallbackName, "Profile"]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }!
        let profile = Profile(
            name: availableName(name), match: match, layout: layout, outputMode: outputMode, followsLetters: follows,
            backButtons: backButtons
        )
        return (profile, warnings)
    }

    private static func json(for layout: KeyLayout) -> Object {
        var buttons: Object = [:]
        var sides: [StickSide: Object] = [.left: [:], .right: [:]]
        for (input, binding) in layout.bindings {
            let value: Any = if case .key(let key) = binding { key.token } else { NSNull() }
            switch input {
            case .button(let button): buttons[button.rawValue] = value
            case .stick(let side, let direction): sides[side]![direction.rawValue] = value
            }
        }
        var sticks: Object = ["left": sides[.left]!, "right": sides[.right]!]
        if let threshold = layout.threshold { sticks["threshold"] = threshold }
        return ["buttons": buttons, "sticks": sticks]
    }
}
