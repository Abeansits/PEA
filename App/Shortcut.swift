import AppKit
import Carbon.HIToolbox
import PEACore
import SwiftUI

/// A global shortcut. At least one of ⌘, ⌥, or ⌃ is required, so a plain
/// letter is never stolen from the frontmost app.
struct AppShortcut: Codable, Equatable {
    var key: String
    var command: Bool
    var shift: Bool
    var option: Bool
    var control: Bool

    static let showHistory = AppShortcut(key: "c", command: true, shift: true, option: false, control: false)
    static let pasteNext = AppShortcut(key: "v", command: true, shift: true, option: false, control: false)
    /// ⌃⌥A: next to the window shortcuts, on a letter they leave free.
    static let textActions = AppShortcut(key: "a", command: false, shift: false, option: true, control: true)
    /// ⌃⌥S, for "speak": the next free letter beside ⌃⌥A.
    static let dictation = AppShortcut(key: "s", command: false, shift: false, option: true, control: true)
    /// ⌃⌥W, for "wake": a letter the window shortcuts leave free.
    static let adrenaline = AppShortcut(key: "w", command: false, shift: false, option: true, control: true)
    /// ⌃⌥P, for PEA. Not ⌃⌥Space: macOS can use that to switch input sources.
    static let keyMap = AppShortcut(key: "p", command: false, shift: false, option: true, control: true)

    var symbols: String {
        var text = ""
        if control { text += "⌃" }
        if option { text += "⌥" }
        if shift { text += "⇧" }
        if command { text += "⌘" }
        text += key.uppercased()
        return text
    }

    var carbonModifiers: UInt32 {
        var mask: UInt32 = 0
        if command { mask |= UInt32(cmdKey) }
        if shift { mask |= UInt32(shiftKey) }
        if option { mask |= UInt32(optionKey) }
        if control { mask |= UInt32(controlKey) }
        return mask
    }

    var modifierFlags: NSEvent.ModifierFlags {
        var flags = NSEvent.ModifierFlags()
        if command { flags.insert(.command) }
        if shift { flags.insert(.shift) }
        if option { flags.insert(.option) }
        if control { flags.insert(.control) }
        return flags
    }

    var character: Character { key.first ?? "v" }

    func addingOption() -> AppShortcut {
        var copy = self
        copy.option = true
        return copy
    }

    init(key: String, command: Bool, shift: Bool, option: Bool, control: Bool) {
        self.key = String(key.lowercased().prefix(1))
        self.command = command
        self.shift = shift
        self.option = option
        self.control = control
    }

    init?(event: NSEvent) {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard mods.contains(.command) || mods.contains(.option) || mods.contains(.control) else { return nil }
        guard event.keyCode != UInt16(kVK_Escape) else { return nil }
        guard let raw = event.charactersIgnoringModifiers?.lowercased(),
              raw.count == 1, let character = raw.first,
              let scalar = character.unicodeScalars.first, scalar.value >= 32, scalar.value < 0xF700,
              character.isLetter || character.isNumber || character.isPunctuation || character.isSymbol
        else { return nil }
        self.init(
            key: String(character),
            command: mods.contains(.command),
            shift: mods.contains(.shift),
            option: mods.contains(.option),
            control: mods.contains(.control)
        )
    }
}

struct ShortcutField: View {
    let title: String
    @Binding var shortcut: AppShortcut
    /// Set by a field that also takes one modifier key pressed on its own
    /// (Dictation). While it holds a key, that key is shown and `shortcut`
    /// is not in use.
    var holdKey: Binding<HoldKey?>?
    var reserved: [AppShortcut]
    var onRecording: (Bool) -> Void

    @State private var recording = false
    @State private var keys = KeyMonitor()

    var body: some View {
        LabeledContent(title) {
            Button(recording ? prompt : holdKey?.wrappedValue?.label ?? shortcut.symbols) {
                recording.toggle()
            }
            .buttonStyle(.bordered)
            .tint(recording ? Color.accentColor : nil)
            .font(recording ? .body : .body.monospaced())
            .frame(minWidth: 148)
        }
        .onChange(of: recording) { _, isOn in
            onRecording(isOn)
            if isOn {
                listen()
            } else {
                // Removing the monitor inside its own callback is unsafe.
                DispatchQueue.main.async { keys.stop() }
            }
        }
        // Switching Settings tabs or closing the window mid-recording must
        // end it, or every global shortcut stays unregistered.
        .onDisappear {
            keys.stop()
            endRecording()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
            endRecording()
        }
    }

    private var prompt: String {
        holdKey == nil ? "Type a shortcut…" : "Shortcut, or one key…"
    }

    /// Never called from inside the key monitor, so stopping it here is safe.
    private func endRecording() {
        guard recording else { return }
        keys.stop()
        recording = false
        onRecording(false)
    }

    private func listen() {
        let shortcut = $shortcut
        let recording = $recording
        let reserved = reserved
        let holdKey = holdKey
        // One per key: whichever is pressed and let go on its own wins.
        var trackers = holdKey == nil ? [] : HoldKey.allCases.map(HoldKeyTracker.init)
        var typed = false
        keys.start(modifiers: holdKey != nil) { event in
            if event.type == .flagsChanged {
                let flags = event.modifierFlags
                for index in trackers.indices
                where trackers[index].modifiersChanged(keyCode: event.keyCode, flags: flags.rawValue) == .released {
                    holdKey?.wrappedValue = trackers[index].key
                    recording.wrappedValue = false
                    return
                }
                // Everything is up again and nothing was taken: a modifier
                // that can't be a hold key (the left ones, ⇧).
                if flags.intersection([.command, .option, .control, .shift, .function]).isEmpty {
                    if !typed { NSSound.beep() }
                    typed = false
                }
                return
            }
            typed = true
            for index in trackers.indices { _ = trackers[index].otherKeyPressed() }
            if event.keyCode == UInt16(kVK_Escape) {
                recording.wrappedValue = false
                return
            }
            guard let next = AppShortcut(event: event), !reserved.contains(next) else {
                NSSound.beep()
                return
            }
            shortcut.wrappedValue = next
            holdKey?.wrappedValue = nil
            recording.wrappedValue = false
        }
    }
}

private final class KeyMonitor {
    private var token: Any?

    /// Key presses are swallowed. Modifier changes, when asked for, are
    /// passed on.
    func start(modifiers: Bool = false, _ handle: @escaping (NSEvent) -> Void) {
        stop()
        token = NSEvent.addLocalMonitorForEvents(matching: modifiers ? [.keyDown, .flagsChanged] : .keyDown) { event in
            handle(event)
            return event.type == .flagsChanged ? event : nil
        }
    }

    func stop() {
        if let token { NSEvent.removeMonitor(token) }
        token = nil
    }
}
