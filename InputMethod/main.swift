import Cocoa
import InputMethodKit
import os

/// The connection to macOS, for as long as the process runs.
final class InputMethodDelegate: NSObject, NSApplicationDelegate {
    private var server: IMKServer?

    func applicationDidFinishLaunching(_ note: Notification) {
        let id = Bundle.main.bundleIdentifier ?? ""
        server = IMKServer(name: Bundle.main.object(forInfoDictionaryKey: "InputMethodConnectionName") as? String,
                           bundleIdentifier: id)
        if server == nil { Logger(subsystem: "PEA", category: "typing").fault("IMKServer failed to start") }
    }
}

let delegate = InputMethodDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.run()
