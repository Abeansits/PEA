import AppKit
import Carbon.HIToolbox

/// The key of a global shortcut.
enum HotKey: Equatable {
    /// Found in the current keyboard layout, so it follows Dvorak, AZERTY etc.
    case character(Character)
    /// A key that doesn't move between layouts: an arrow, ↩, ⌫ (`kVK_…`).
    case code(Int)
}

/// System-wide shortcuts via Carbon's RegisterEventHotKey: no Accessibility
/// permission needed, no third-party dependency, stable for 20+ years.
@MainActor
final class HotKeyCenter {
    private struct Entry {
        let key: HotKey
        let modifiers: UInt32
        let action: () -> Void
        /// Runs when the key comes back up. Hold-to-talk needs it.
        let release: (() -> Void)?
        var ref: EventHotKeyRef?
    }

    private var entries: [UInt32: Entry] = [:]
    private var nextID: UInt32 = 1
    private var handler: EventHandlerRef?
    private static let signature: OSType = 0x5045_4121 // 'PEA!'

    init() {
        let specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData -> OSStatus in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
            )
            guard status == noErr else { return status }
            let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
            let released = GetEventKind(event) == UInt32(kEventHotKeyReleased)
            MainActor.assumeIsolated {
                guard let entry = center.entries[hotKeyID.id] else { return }
                if released {
                    entry.release?()
                } else {
                    entry.action()
                }
            }
            return noErr
        }, specs.count, specs, Unmanaged.passUnretained(self).toOpaque(), &handler)

        // Shortcuts are bound to key codes, so follow keyboard layout switches.
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reregisterAll() }
        }
    }

    /// Registers ⌘⇧`character` etc. Returns false if another app already owns it.
    @discardableResult
    func register(_ character: Character, modifiers: UInt32, action: @escaping () -> Void) -> Bool {
        register(.character(character), modifiers: modifiers, action: action)
    }

    @discardableResult
    func register(_ key: HotKey, modifiers: UInt32, action: @escaping () -> Void) -> Bool {
        add(key, modifiers: modifiers, action: action, onRelease: nil).installed
    }

    /// A shortcut that also reports the key coming back up. Carbon doesn't
    /// promise the release when ⌃ or ⌥ is let go first, so a caller that
    /// depends on it should also watch the key itself.
    @discardableResult
    func register(
        _ character: Character, modifiers: UInt32,
        onPress: @escaping () -> Void, onRelease: @escaping () -> Void
    ) -> Bool {
        add(.character(character), modifiers: modifiers, action: onPress, onRelease: onRelease).installed
    }

    /// A shortcut held only for a moment (Escape while dictating). Returns
    /// a token for `unregister`, or nil when the key couldn't be taken.
    /// `unregisterAll()` drops it like any other.
    func registerTemporary(_ key: HotKey, modifiers: UInt32, action: @escaping () -> Void) -> UInt32? {
        let (id, installed) = add(key, modifiers: modifiers, action: action, onRelease: nil)
        guard installed else {
            entries[id] = nil
            return nil
        }
        return id
    }

    func unregister(_ token: UInt32) {
        guard let entry = entries.removeValue(forKey: token) else { return }
        if let ref = entry.ref { UnregisterEventHotKey(ref) }
    }

    /// A shortcut that couldn't be installed stays in `entries`: a
    /// keyboard layout switch tries it again.
    private func add(
        _ key: HotKey, modifiers: UInt32, action: @escaping () -> Void, onRelease: (() -> Void)?
    ) -> (id: UInt32, installed: Bool) {
        let id = nextID
        nextID += 1
        entries[id] = Entry(key: key, modifiers: modifiers, action: action, release: onRelease)
        return (id, install(id))
    }

    private func install(_ id: UInt32) -> Bool {
        guard var entry = entries[id] else { return false }
        let keyCode: CGKeyCode
        switch entry.key {
        case .code(let code):
            keyCode = CGKeyCode(code)
        case .character(let character):
            guard let code = KeyboardLayout.keyCode(for: character) ?? KeyboardLayout.ansiKeyCode(for: character) else {
                Log.app.error("No key code for shortcut \(String(character), privacy: .public)")
                return false
            }
            keyCode = code
        }
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(keyCode), entry.modifiers, EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(), 0, &ref
        )
        entry.ref = ref
        entries[id] = entry
        if status != noErr {
            Log.app.error("Could not register shortcut for key \(keyCode): \(status)")
        }
        return status == noErr
    }

    func unregisterAll() {
        for entry in entries.values {
            if let ref = entry.ref { UnregisterEventHotKey(ref) }
        }
        entries.removeAll()
    }

    /// Releases every hot key before installing any: a new layout can move
    /// one shortcut onto a key another still holds (the ⌃⌥ letters swap
    /// places between QWERTY and Dvorak). Ids follow registration order, so
    /// the clipboard shortcuts keep their priority.
    private func reregisterAll() {
        for id in entries.keys {
            if let ref = entries[id]?.ref { UnregisterEventHotKey(ref) }
            entries[id]?.ref = nil
        }
        for id in entries.keys.sorted() {
            _ = install(id)
        }
    }
}

enum KeyboardLayout {
    /// The key code that produces `character` together with ⌘ in the current
    /// layout (so Dvorak, AZERTY, "Dvorak – QWERTY ⌘" all do the right thing).
    static func keyCode(for character: Character) -> CGKeyCode? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let layoutData = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        let target = Array(String(character).lowercased().utf16)
        let commandModifier = UInt32((cmdKey >> 8) & 0xFF)

        return layoutData.withUnsafeBytes { buffer -> CGKeyCode? in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            for code in UInt16(0)..<128 {
                var deadKeyState: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    layout, code, UInt16(kUCKeyActionDisplay), commandModifier,
                    UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                    &deadKeyState, chars.count, &length, &chars
                )
                if status == noErr, length == target.count, Array(chars.prefix(length)) == target {
                    return CGKeyCode(code)
                }
            }
            return nil
        }
    }

    /// Fallback for layouts without Latin letters (macOS maps ⌘ shortcuts to
    /// the QWERTY positions there).
    static func ansiKeyCode(for character: Character) -> CGKeyCode? {
        guard let letter = character.lowercased().first else { return nil }
        return ansiKeys[letter].map { CGKeyCode($0) }
    }

    private static let ansiKeys: [Character: Int] = [
        "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D,
        "e": kVK_ANSI_E, "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H,
        "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L,
        "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O, "p": kVK_ANSI_P,
        "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
        "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X,
        "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3,
        "4": kVK_ANSI_4, "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7,
        "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        "[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket,
    ]
}
