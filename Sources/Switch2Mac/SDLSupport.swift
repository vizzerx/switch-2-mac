import Foundation
import Switch2Core

/// Settings for games built on SDL, which read them from the environment.
/// macOS passes it on to apps opened afterwards, until logout.
enum SDLSupport {
    enum Setting: String {
        case buttonNames = "SDL_GAMECONTROLLERCONFIG"
        /// Reads controllers while another app is in front.
        case background = "SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS"

        fileprivate var value: String {
            switch self {
            case .buttonNames: USBController.sdlMapping
            case .background: "1"
            }
        }
    }

    private static let queue = DispatchQueue(label: "sdl-support", qos: .utility)

    static func set(_ setting: Setting, _ enabled: Bool) {
        let (variable, value) = (setting.rawValue, setting.value)
        queue.async {
            let current = launchctl(["getenv", variable]).trimmingCharacters(in: .whitespacesAndNewlines)
            let isOurs = current == value
            if enabled, current.isEmpty {
                _ = launchctl(["setenv", variable, value])
                Log.info("SDL: \(setting) set for apps opened from now on")
            } else if enabled, !isOurs {
                Log.info("SDL: \(variable) is already in use and stays as it is")
            } else if !enabled, isOurs {
                _ = launchctl(["unsetenv", variable])
            }
        }
    }

    /// Returns once earlier changes are done, before the app quits.
    static func finish() { queue.sync {} }

    private static func launchctl(_ arguments: [String]) -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(filePath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch {
            Log.error("launchctl: \(error.localizedDescription)")
            return ""
        }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: output, as: UTF8.self)
    }
}
