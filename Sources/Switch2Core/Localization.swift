import Foundation
import Observation
import os

/// The language of the app, which can change while it runs.
///
/// The choice is stored where macOS keeps the language set for one app in
/// System Settings, so both places always agree and Sparkle follows as well.
public final class Localization: Observable, Sendable {
    public enum Choice: String, CaseIterable, Sendable {
        case system, english = "en", thai = "th"
    }

    public static let shared = Localization()

    private struct State {
        var choice = Choice.system
        var bundle: Bundle
    }

    private static let key = "AppleLanguages"
    private let main: Bundle
    private let domain: String
    private let state: OSAllocatedUnfairLock<State>
    private let registrar = ObservationRegistrar()

    init(main: Bundle = .main, domain: String? = nil) {
        self.main = main
        self.domain = domain ?? main.bundleIdentifier ?? "switch-2-mac"
        state = OSAllocatedUnfairLock(uncheckedState: State(bundle: main))
        let stored = (UserDefaults.standard.persistentDomain(forName: self.domain)?[Self.key] as? [String])?.first
        apply(Choice.allCases.first { stored?.hasPrefix($0.rawValue) == true } ?? .system)
    }

    public var choice: Choice {
        get {
            registrar.access(self, keyPath: \.choice)
            return state.withLockUnchecked { $0.choice }
        }
        set {
            registrar.withMutation(of: self, keyPath: \.choice) { apply(newValue) }
            var values = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
            values[Self.key] = newValue == .system ? nil : [newValue.rawValue]
            UserDefaults.standard.setPersistentDomain(values, forName: domain)
        }
    }

    /// Holds the strings in use. Reading it in a view makes the view follow the language.
    var bundle: Bundle {
        registrar.access(self, keyPath: \.choice)
        return state.withLockUnchecked { $0.bundle }
    }

    private func apply(_ choice: Choice) {
        let language = choice == .system ? systemLanguage : choice.rawValue
        let bundle = language.flatMap { main.url(forResource: $0, withExtension: "lproj") }.flatMap(Bundle.init(url:))
        state.withLockUnchecked { $0 = State(choice: choice, bundle: bundle ?? main) }
    }

    /// Asked anew, because the bundle settles on a language at launch.
    private var systemLanguage: String? {
        let wanted = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?[Self.key] as? [String]
        return Bundle.preferredLocalizations(from: main.localizations, forPreferences: wanted).first
    }
}

/// `text` in the language of the app. The English text is the key, so a
/// missing translation shows up in English.
public func tr(_ text: String.LocalizationValue) -> String {
    String(localized: text, bundle: Localization.shared.bundle)
}
