import Foundation
import Observation
import os
import Testing
@testable import Switch2Core

@Suite(.serialized) struct LocalizationTests {
    /// A bundle with a Thai text, and its own settings domain.
    private func makeBundle() throws -> (bundle: Bundle, domain: String) {
        let domain = "switch-2-mac-tests"
        UserDefaults.standard.removePersistentDomain(forName: domain)
        let folder = URL.temporaryDirectory.appending(path: "\(domain)-\(UUID().uuidString).bundle")
        for (language, text) in [("en", "Off"), ("th", "ปิด")] {
            let lproj = folder.appending(path: "Contents/Resources/\(language).lproj")
            try FileManager.default.createDirectory(at: lproj, withIntermediateDirectories: true)
            try Data("\"Off\" = \"\(text)\";\n\"%lld%% left\" = \"\(text) %lld%%\";".utf8)
                .write(to: lproj.appending(path: "Localizable.strings"))
        }
        let info = ["CFBundleIdentifier": domain, "CFBundleDevelopmentRegion": "en"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: folder.appending(path: "Contents/Info.plist"))
        return (try #require(Bundle(url: folder)), domain)
    }

    @Test func switchesWhileRunning() throws {
        let (bundle, domain) = try makeBundle()
        defer {
            UserDefaults.standard.removePersistentDomain(forName: domain)
            try? FileManager.default.removeItem(at: bundle.bundleURL)
        }
        let localization = Localization(main: bundle)
        #expect(localization.choice == .system)

        let changed = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking { _ = localization.bundle } onChange: { changed.withLock { $0 = true } }
        localization.choice = .thai
        #expect(changed.withLock { $0 }, "views follow the change")
        #expect(String(localized: "Off", bundle: localization.bundle) == "ปิด")
        #expect(String(localized: "\(5)% left", bundle: localization.bundle) == "ปิด 5%")
        #expect(String(localized: "Missing", bundle: localization.bundle) == "Missing")
        #expect(Localization(main: bundle).choice == .thai, "kept for the next launch")

        localization.choice = .english
        #expect(String(localized: "Off", bundle: localization.bundle) == "Off")
        localization.choice = .system
        #expect(UserDefaults.standard.persistentDomain(forName: domain)?["AppleLanguages"] == nil)
    }
}
