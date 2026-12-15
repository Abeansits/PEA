import AppKit
import CoreGraphics
import PEACore

/// Catches presses of the extra mouse buttons (wheel click, back, forward)
/// with a `CGEvent` tap and swallows the ones that are remapped.
///
/// The tap sees only "other" mouse buttons: never the keyboard, left or
/// right clicks, pointer moves or scrolling. Swallowing events needs an
/// active tap, which macOS allows only with the Accessibility permission;
/// until then `tapCreate` fails and PEA tries again every few seconds.
///
/// The tap runs on the main run loop, so it waits on whatever the main
/// thread is doing. If PEA stalls past the system's limit, macOS disables
/// the tap and PEA turns it back on with the next event it gets.
@MainActor
final class MouseButtonTap {
    var router = MouseButtonRouter()
    var onAction: ((MouseButtonAction) -> Void)?

    var isInstalled: Bool { tap != nil }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var retryTimer: Timer?

    private static let retryInterval: TimeInterval = 3

    func start() {
        guard tap == nil, retryTimer == nil else { return }
        guard !install() else { return }
        Log.mouse.info("Mouse button tap not allowed yet; retrying every \(Self.retryInterval, privacy: .public) s")
        retryTimer = Timer.scheduledTimer(withTimeInterval: Self.retryInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.install() else { return }
                self.retryTimer?.invalidate()
                self.retryTimer = nil
            }
        }
    }

    func stop() {
        retryTimer?.invalidate()
        retryTimer = nil
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        tap = nil
        source = nil
        router.reset()
    }

    private func install() -> Bool {
        let types: [CGEventType] = [.otherMouseDown, .otherMouseDragged, .otherMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: mouseButtonTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        Log.mouse.info("Mouse button tap installed")
        return true
    }

    /// True keeps the event, false swallows it.
    fileprivate func handle(type: CGEventType, event: CGEvent) -> Bool {
        let phase: MouseButtonRouter.Phase
        switch type {
        case .otherMouseDown: phase = .down
        case .otherMouseDragged: phase = .dragged
        case .otherMouseUp: phase = .up
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            Log.mouse.info("Mouse button tap was disabled; turning it back on")
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            router.reset()
            return true
        default:
            return true
        }
        let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        switch router.route(button: button, phase: phase) {
        case .passThrough:
            return true
        case .swallow:
            return false
        case .perform(let action):
            // Post after the tap returns, so the keystroke never waits on it.
            DispatchQueue.main.async { [weak self] in self?.onAction?(action) }
            return false
        }
    }
}

/// Runs on the main run loop, where the tap's source was added.
private func mouseButtonTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<MouseButtonTap>.fromOpaque(userInfo).takeUnretainedValue()
    let keep = MainActor.assumeIsolated { tap.handle(type: type, event: event) }
    return keep ? Unmanaged.passUnretained(event) : nil
}
