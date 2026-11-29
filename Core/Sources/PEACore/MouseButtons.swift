import Foundation

/// An extra mouse button PEA can remap, by its `CGEvent` button number.
/// 0 and 1 (left and right) are never touched.
public enum MouseButton: Int, CaseIterable, Sendable {
    /// Clicking the scroll wheel.
    case middle = 2
    /// The rear side button, "button 4" in most apps.
    case back = 3
    /// The front side button, "button 5".
    case forward = 4

    public var title: String {
        switch self {
        case .middle: "Wheel click"
        case .back: "Back button (button 4)"
        case .forward: "Forward button (button 5)"
        }
    }

    public var defaultAction: MouseButtonAction {
        switch self {
        case .middle: .leaveAlone
        case .back: .back
        case .forward: .forward
        }
    }
}

/// What a remapped button does instead of its click.
public enum MouseButtonAction: String, CaseIterable, Codable, Sendable {
    /// The app gets the click as usual.
    case leaveAlone
    case back
    case forward
    case previousTab
    case nextTab

    public var title: String {
        switch self {
        case .leaveAlone: "Leave alone"
        case .back: "Back (⌘[)"
        case .forward: "Forward (⌘])"
        case .previousTab: "Previous tab (⌃⇧⇥)"
        case .nextTab: "Next tab (⌃⇥)"
        }
    }

    /// The keystroke sent in place of the click. Nil means the click passes through.
    public var keystroke: MouseKeystroke? {
        switch self {
        case .leaveAlone: nil
        case .back: MouseKeystroke(.character("["), command: true)
        case .forward: MouseKeystroke(.character("]"), command: true)
        case .previousTab: MouseKeystroke(.tab, shift: true, control: true)
        case .nextTab: MouseKeystroke(.tab, control: true)
        }
    }
}

/// A keystroke described without key codes, so `PEACore` stays free of the
/// keyboard layout. The app turns a character into the key that types it.
public struct MouseKeystroke: Equatable, Sendable {
    public enum Key: Equatable, Sendable {
        case character(Character)
        case tab
    }

    public var key: Key
    public var command: Bool
    public var shift: Bool
    public var control: Bool

    public init(_ key: Key, command: Bool = false, shift: Bool = false, control: Bool = false) {
        self.key = key
        self.command = command
        self.shift = shift
        self.control = control
    }
}

/// Decides, event by event, which button events PEA swallows.
///
/// A remapped button's press runs its action; its drags and release are
/// swallowed too, so the app never sees half a click. A press that passed
/// through has its release pass through as well, even if the setting
/// changed in between.
public struct MouseButtonRouter: Sendable {
    public enum Phase: Sendable {
        case down, dragged, up
    }

    public enum Decision: Equatable, Sendable {
        case passThrough
        case swallow
        case perform(MouseButtonAction)
    }

    public var actions: [MouseButton: MouseButtonAction]
    private var held: Set<Int> = []

    public init(actions: [MouseButton: MouseButtonAction] = [:]) {
        self.actions = actions
    }

    public mutating func route(button: Int, phase: Phase) -> Decision {
        switch phase {
        case .down:
            guard let mapped = MouseButton(rawValue: button),
                  let action = actions[mapped],
                  action.keystroke != nil
            else {
                held.remove(button)
                return .passThrough
            }
            held.insert(button)
            return .perform(action)
        case .dragged:
            return held.contains(button) ? .swallow : .passThrough
        case .up:
            return held.remove(button) != nil ? .swallow : .passThrough
        }
    }

    /// Forgets held buttons, for when the tap stops mid-press.
    public mutating func reset() {
        held.removeAll()
    }
}
