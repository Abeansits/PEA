import AppKit
import Carbon.HIToolbox

/// Puts the No Backspace input method where macOS looks for one, and switches it on and off. macOS only
/// loads input methods from an Input Methods folder, as apps of their own, so PEA carries a copy.
@MainActor
enum InputMethodInstaller {
    private static let name = "PEA No Backspace"
    private static let place = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Input Methods/\(name).app")
    private static var bundled: URL? { Bundle.main.url(forResource: name, withExtension: "app") }

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: place.path) }
    static var isOn: Bool { flag(kTISPropertyInputSourceIsEnabled) }
    static var isInUse: Bool { flag(kTISPropertyInputSourceIsSelected) }

    private static var source: TISInputSource? {
        let filter = [kTISPropertyBundleID as String: TypingPrefs.inputMethodID] as CFDictionary
        return (TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource])?.first
    }

    private static func flag(_ key: CFString) -> Bool {
        guard let source, let value = TISGetInputSourceProperty(source, key) else { return false }
        return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(value).takeUnretainedValue())
    }

    struct Problem: LocalizedError {
        let errorDescription: String?
    }

    /// Switch it on and to it, putting it in place first when it isn't there.
    static func turnOn() throws {
        if !isInstalled { try install() }
        guard let source else { throw Problem(errorDescription: "macOS doesn't list it yet. Log out and in once, then try again.") }
        try check(TISEnableInputSource(source))
        try check(TISSelectInputSource(source))
    }

    static func turnOff() throws {
        guard let source, isOn else { return }
        stopUsing()
        try check(TISDisableInputSource(source))
    }

    /// Back to the ordinary keyboard. The input method stays in the input menu.
    static func stopUsing() {
        guard isInUse, let keyboard = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue() else { return }
        TISSelectInputSource(keyboard)
    }

    static func remove() throws {
        try turnOff()
        if isInstalled { try FileManager.default.removeItem(at: place) }
        stopProcess()
    }

    /// After PEA itself was updated: bring the installed copy along. Does nothing when it was never installed.
    static func updateIfNeeded() {
        guard isInstalled, let bundled, !FileManager.default.contentsEqual(atPath: bundled.path, andPath: place.path) else { return }
        do {
            try install()
            stopProcess()       // macOS starts the new one at the next key
        } catch {
            Log.typing.error("update failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func install() throws {
        guard let bundled else { throw Problem(errorDescription: "This copy of PEA was built without the input method.") }
        let files = FileManager.default, folder = place.deletingLastPathComponent()
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        // Copy next to it, then swap, so there is never half an app in place.
        let copy = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: folder, create: true)
            .appendingPathComponent(place.lastPathComponent)
        defer { try? files.removeItem(at: copy.deletingLastPathComponent()) }
        try files.copyItem(at: bundled, to: copy)
        if isInstalled { _ = try files.replaceItemAt(place, withItemAt: copy) } else { try files.moveItem(at: copy, to: place) }
        try check(TISRegisterInputSource(place as CFURL))
    }

    private static func stopProcess() {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: TypingPrefs.inputMethodID) { app.terminate() }
    }

    private static func check(_ status: OSStatus) throws {
        guard status != noErr else { return }
        throw Problem(errorDescription: "macOS said no (\(status)). Try System Settings → Keyboard → Input Sources.")
    }
}
