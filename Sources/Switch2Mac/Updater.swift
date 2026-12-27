import Sparkle

/// Sparkle, or nothing when the app runs outside its bundle.
@MainActor
final class Updater {
    private let controller: SPUStandardUpdaterController?

    init() {
        let hasFeed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil
        controller = hasFeed
            ? SPUStandardUpdaterController(updaterDelegate: nil, userDriverDelegate: nil) : nil
    }

    var isAvailable: Bool { controller != nil }

    var checksAutomatically: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }

    func checkNow() { controller?.checkForUpdates(nil) }
}
