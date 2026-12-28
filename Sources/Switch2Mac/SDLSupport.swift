import Foundation
import Switch2Core

/// Hands the button names to games built on SDL, which read them from the
/// environment. macOS passes it on to apps opened afterwards, until logout.
enum SDLSupport {
    private static let variable = "SDL_GAMECONTROLLERCONFIG"
    private static let queue = DispatchQueue(label: "sdl-support", qos: .utility)

    static func set(_ enabled: Bool) {
        queue.async {
            let current = launchctl(["getenv", variable]).trimmingCharacters(in: .whitespacesAndNewlines)
            let isOurs = current == USBController.sdlMapping
            if enabled, current.isEmpty {
                _ = launchctl(["setenv", variable, USBController.sdlMapping])
                Log.info("SDL: button names set for apps opened from now on")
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
