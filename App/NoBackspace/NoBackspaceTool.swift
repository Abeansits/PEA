import AppKit
import SwiftUI

/// Type a line without going back; Enter fixes it and sends it. The typing itself happens in the input
/// method (`InputMethod/`), a process macOS runs. This is its switch, its settings and its installer.
@MainActor
final class NoBackspaceTool: NSObject, PEATool {
    let title = "No Backspace"
    let settingsSymbol = "delete.left"
    let statusMenuTitle: String? = "No Backspace"

    func start() { InputMethodInstaller.updateIfNeeded() }

    func settingsView() -> AnyView { AnyView(NoBackspaceSettingsView()) }

    /// No shortcut of its own: macOS switches input methods with ⌃Space or 🌐.
    func installHotKeys(into center: HotKeyCenter) {}

    func menuItems() -> [NSMenuItem] {
        let use = NSMenuItem(title: "Type with No Backspace", action: #selector(toggleUse), keyEquivalent: "")
        use.state = InputMethodInstaller.isInUse ? .on : .off
        use.target = self
        // Without the model there is nothing to switch on. It can always be switched off.
        if TypingModel.missing != nil, !InputMethodInstaller.isInUse { use.action = nil }
        return [use]
    }

    @objc private func toggleUse() {
        do {
            if InputMethodInstaller.isInUse { InputMethodInstaller.stopUsing() } else { try InputMethodInstaller.turnOn() }
        } catch {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = "No Backspace couldn't be switched on"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}
