import AppKit
import PEACore

/// Drag a window to a screen edge or corner and let go to snap it, with a
/// translucent preview of where it will land. Zones are in `DragSnap`.
///
/// A global monitor watches left-button drags in other apps (mouse events
/// need no permission). Only once a drag is underway does it ask
/// Accessibility for the window under the pointer, and it keeps asking
/// only until it can tell whether that window is moving with the pointer.
/// After that the drag costs no Accessibility calls until the drop.
@MainActor
final class WindowDragSnapper {
    private enum State {
        case idle
        /// A drag started; waiting to see whether the window under it moves.
        case checking(window: AXWindow, frame: CGRect, pointer: CGPoint)
        /// The window is moving with the pointer.
        case moving(window: AXWindow, original: CGRect, zone: Zone?)
        /// Not a window move (text selection, a resize, the desktop…).
        case ignoring
    }

    private struct Zone: Equatable {
        var action: WindowAction
        var target: CGRect
    }

    private let windows: WindowManager
    private let preview = SnapPreview()
    private var monitor: Any?
    private var state = State.idle
    /// Where the button went down, in Accessibility coordinates.
    private var downPoint: CGPoint?

    /// Give up on a drag once the pointer has gone this far and the window
    /// under it hasn't moved.
    private static let giveUpDistance: CGFloat = 40

    init(windows: WindowManager) {
        self.windows = windows
    }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        reset()
    }

    private func handle(_ event: NSEvent) {
        let pointer = Self.pointer()
        switch event.type {
        case .leftMouseDown:
            reset()
            downPoint = pointer
        case .leftMouseDragged:
            dragged(to: pointer)
        case .leftMouseUp:
            if case .moving(let window, let original, let zone?) = state {
                windows.snap(window, to: zone.target, from: original)
            }
            reset()
        default:
            break
        }
    }

    private func dragged(to pointer: CGPoint) {
        switch state {
        case .idle:
            guard downPoint != nil, WindowManager.isTrusted,
                  let window = AXWindow.at(pointer), let frame = window.frame
            else { state = .ignoring; return }
            state = .checking(window: window, frame: frame, pointer: pointer)

        case .checking(let window, let frame, let first):
            guard let now = window.frame, !DragSnap.isResize(from: frame, to: now) else {
                state = .ignoring
                return
            }
            if DragSnap.isMove(from: frame, to: now) {
                // A dragged window follows the pointer one to one, so where
                // it started is where it is now minus how far the pointer
                // has come since the button went down.
                let down = downPoint ?? first
                let original = now.offsetBy(dx: down.x - pointer.x, dy: down.y - pointer.y)
                state = .moving(window: window, original: original, zone: nil)
                updateZone(window: window, original: original, pointer: pointer)
            } else if hypot(pointer.x - first.x, pointer.y - first.y) > Self.giveUpDistance {
                state = .ignoring
            }

        case .moving(let window, let original, _):
            updateZone(window: window, original: original, pointer: pointer)

        case .ignoring:
            break
        }
    }

    private func updateZone(window: AXWindow, original: CGRect, pointer: CGPoint) {
        let displays = WindowManager.displays()
        var zone: Zone?
        if let index = DragSnap.displayIndex(at: pointer, among: displays),
           let action = DragSnap.action(at: pointer, screen: displays[index].frame),
           let region = action.region {
            zone = Zone(action: action, target: WindowLayout.frame(of: region, in: displays[index].visibleFrame))
        }
        if case .moving(_, _, let current) = state, current == zone { return }
        state = .moving(window: window, original: original, zone: zone)
        if let zone {
            preview.show(zone.target)
        } else {
            preview.hide()
        }
    }

    private func reset() {
        state = .idle
        downPoint = nil
        preview.hide()
    }

    /// The pointer in Accessibility coordinates.
    private static func pointer() -> CGPoint {
        let location = NSEvent.mouseLocation
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: location.x, y: mainHeight - location.y)
    }
}

/// The translucent rectangle that shows where a dropped window will go.
/// It never takes clicks or focus.
@MainActor
private final class SnapPreview {
    private lazy var panel: NSPanel = {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.animationBehavior = .none

        let view = NSView()
        view.wantsLayer = true
        view.layer?.cornerRadius = 10
        view.layer?.borderWidth = 2
        panel.contentView = view
        return panel
    }()

    /// `target` is in Accessibility coordinates.
    func show(_ target: CGRect) {
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        let frame = WindowLayout.flipped(target, mainScreenHeight: mainHeight).insetBy(dx: 4, dy: 4)
        if let layer = panel.contentView?.layer {
            let accent = NSColor.controlAccentColor
            layer.backgroundColor = accent.withAlphaComponent(0.18).cgColor
            layer.borderColor = accent.withAlphaComponent(0.6).cgColor
        }
        // No animation: an animated setFrame blocks the main thread, and
        // with it the drag events.
        panel.setFrame(frame, display: true)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
    }
}
