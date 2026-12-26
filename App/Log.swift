import os

/// Unified logging. Clipboard contents are never logged.
enum Log {
    static let app = Logger(subsystem: "PEA", category: "app")
    static let sync = Logger(subsystem: "PEA", category: "sync")
    /// Why a selection or cursor click showed no strip. Roles and lengths
    /// only, never the text.
    static let textActions = Logger(subsystem: "PEA", category: "textActions")
    /// Dictation timings and failures. Never what was said.
    static let dictation = Logger(subsystem: "PEA", category: "dictation")
    static let mouse = Logger(subsystem: "PEA", category: "mouse")
    /// Installing the No Backspace input method. The input method logs here too, never what was typed.
    static let typing = Logger(subsystem: "PEA", category: "typing")
    /// Keep-awake failures. No clipboard text.
    static let caffeine = Logger(subsystem: "PEA", category: "caffeine")
}
