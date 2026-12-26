import Foundation
import os

/// Unified logging. Clipboard contents are never logged.
enum Log {
    static let app = Logger(subsystem: "PEA", category: "app")
    static let sync = Logger(subsystem: "PEA", category: "sync")
    /// Why a selection or cursor click showed no strip. Roles and lengths
    /// only, never the text.
    static let textActions = Logger(subsystem: "PEA", category: "textActions")
    /// Why a recording started and ended, timings and failures. Never what
    /// was said.
    static let dictation = FileLog(category: "dictation")
    static let mouse = Logger(subsystem: "PEA", category: "mouse")
    /// Installing the No Backspace input method. The input method logs here too, never what was typed.
    static let typing = Logger(subsystem: "PEA", category: "typing")
    /// Keep-awake failures. No clipboard text.
    static let caffeine = Logger(subsystem: "PEA", category: "caffeine")
}

/// Unified logging, copied to `~/Library/Logs/PEA/<category>.log`. Only an
/// admin can read the system log, and PEA has to be debuggable without one.
/// Everything written here is readable, so never pass it private text.
final class FileLog: Sendable {
    private let logger: Logger
    private let file: URL
    private let queue: DispatchQueue

    /// Past this the file starts over.
    private static let maximumBytes: UInt64 = 256 * 1024

    init(category: String) {
        logger = Logger(subsystem: "PEA", category: category)
        file = URL.libraryDirectory.appending(path: "Logs/PEA/\(category).log")
        queue = DispatchQueue(label: "PEA.log.\(category)", qos: .utility)
    }

    func notice(_ message: String) {
        logger.notice("\(message, privacy: .public)")
        append(message)
    }

    func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
        append("error: " + message)
    }

    private func append(_ message: String) {
        let date = Date()
        queue.async { [file] in
            let time = date.formatted(.iso8601.time(includingFractionalSeconds: true))
            let line = Data("\(time) \(message)\n".utf8)
            if let handle = try? FileHandle(forWritingTo: file) {
                defer { try? handle.close() }
                if let size = try? handle.seekToEnd(), size > Self.maximumBytes {
                    try? handle.truncate(atOffset: 0)
                }
                try? handle.write(contentsOf: line)
            } else {
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? line.write(to: file)
            }
        }
    }
}
