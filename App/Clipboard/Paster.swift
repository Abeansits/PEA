import AppKit

/// Sends ⌘V (and ⌘C, ⌘X and ⌘A, for text actions, and Mouse's remapped
/// buttons) to the frontmost app.
///
/// Those keystrokes need the PostEvent privilege (`CGPreflightPostEventAccess`).
/// It appears in the same Settings list as Accessibility, called Device
/// Control and Data Access on macOS 27. `AXIsProcessTrusted` is a different
/// check: it stays false for an ad-hoc app after that list is already on,
/// and prompting from it asks again on every paste.
enum Paster {
    private static var didRequestPostAccess = false

    static var canPostEvents: Bool { CGPreflightPostEventAccess() }

    /// Shows the system prompt that leads to System Settings.
    static func requestAccess() {
        didRequestPostAccess = true
        _ = CGRequestPostEventAccess()
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// The text is on the clipboard either way, so a manual ⌘V still works.
    /// A missing grant prompts at most once per launch; the keystroke is
    /// posted anyway, because macOS delivers it once that dialog is dismissed.
    static func paste() {
        postCommandKey("v")
    }

    static func copy() {
        postCommandKey("c")
    }

    static func cut() {
        postCommandKey("x")
    }

    static func selectAll() {
        postCommandKey("a")
    }

    private static func postCommandKey(_ character: Character) {
        guard let key = KeyboardLayout.keyCode(for: character) ?? KeyboardLayout.ansiKeyCode(for: character) else { return }
        postKey(key, flags: .maskCommand)
    }

    /// Posts one key press with exactly `flags` held.
    static func postKey(_ key: CGKeyCode, flags: CGEventFlags) {
        if !canPostEvents, !didRequestPostAccess {
            requestAccess()
        }
        let source = CGEventSource(stateID: .combinedSessionState)
        // Ignore the user's still-held ⇧ etc. while our keystroke goes through.
        source?.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitSystemDefinedEvents],
            state: .eventSuppressionStateSuppressionInterval
        )
        let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        down?.flags = flags
        up?.flags = flags
        down?.post(tap: .cgSessionEventTap)
        up?.post(tap: .cgSessionEventTap)
    }
}
