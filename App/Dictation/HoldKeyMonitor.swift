import AppKit
import Carbon.HIToolbox
import PEACore

/// Reports modifier keys going down and coming up, in every app. A lone
/// modifier is not a hot key Carbon can register, so `HoldKey` is watched
/// here. Modifier changes carry no text.
@MainActor
final class HoldKeyMonitor {
    private var tokens: [Any] = []

    /// `handle` gets the key that changed and the modifier flags after it.
    func start(_ handle: @escaping (_ keyCode: UInt16, _ flags: UInt) -> Void) {
        stop()
        let global = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { event in
            MainActor.assumeIsolated { handle(event.keyCode, event.modifierFlags.rawValue) }
        }
        // The global monitor is not told about PEA's own windows.
        let local = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            MainActor.assumeIsolated { handle(event.keyCode, event.modifierFlags.rawValue) }
            return event
        }
        tokens = [global, local].compactMap { $0 }
    }

    func stop() {
        tokens.forEach(NSEvent.removeMonitor)
        tokens = []
    }

    /// How many keys that aren't modifiers have gone down since login. It
    /// changes when one is pressed; reading it needs no permission.
    static var keyPresses: UInt32 {
        CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
    }
}

extension HoldKey {
    var label: String {
        switch self {
        case .rightOption: return "Right ⌥"
        case .rightCommand: return "Right ⌘"
        case .rightControl: return "Right ⌃"
        case .function: return "Fn (🌐)"
        }
    }

    /// What Carbon sees held while this key is down. It has no Fn.
    var carbonModifiers: UInt32 {
        switch self {
        case .rightOption: return UInt32(optionKey)
        case .rightCommand: return UInt32(cmdKey)
        case .rightControl: return UInt32(controlKey)
        case .function: return 0
        }
    }
}
