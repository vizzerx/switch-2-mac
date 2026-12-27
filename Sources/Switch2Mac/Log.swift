import Foundation
import os

/// Writes to the unified log and to a file users can attach to a bug report.
enum Log {
    static let folder = URL.libraryDirectory.appending(path: "Logs/\(AppInfo.name)")

    private static let logger = Logger(subsystem: AppInfo.bundleIdentifier, category: "bridge")
    private static let queue = DispatchQueue(label: "log", qos: .utility)
    private static let file = folder.appending(path: "bridge.log")
    private static let maximumSize = 1_000_000

    static func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
        write("INFO", message)
    }

    static func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
        write("ERROR", message)
    }

    /// Waits for pending lines, before the app quits.
    static func flush() { queue.sync {} }

    private static func write(_ level: String, _ message: String) {
        let line = "\(Date.now.formatted(.iso8601)) [\(level)] \(message)\n"
        queue.async {
            // Logging must never get in the way of the bridge, so errors are dropped
            let files = FileManager.default
            try? files.createDirectory(at: folder, withIntermediateDirectories: true)
            let size = (try? files.attributesOfItem(atPath: file.path)[.size] as? Int) ?? nil
            if let size, size > maximumSize {
                let old = folder.appending(path: "bridge.old.log")
                try? files.removeItem(at: old)
                try? files.moveItem(at: file, to: old)
            }
            if !files.fileExists(atPath: file.path) { files.createFile(atPath: file.path, contents: nil) }
            guard let handle = try? FileHandle(forWritingTo: file) else { return }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        }
    }
}

enum AppInfo {
    static let name = "Switch 2 Mac"
    static let bundleIdentifier = "io.github.vizzerx.switch-2-mac"
    static let repository = "https://github.com/vizzerx/switch-2-mac"
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
}
