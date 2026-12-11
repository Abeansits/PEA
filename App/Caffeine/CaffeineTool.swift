import AppKit
import Combine
import PEACore
import SwiftUI

@MainActor
final class CaffeineTool: NSObject, PEATool {
    let id = "caffeine"
    let title = "Caffeine"
    let settingsSymbol = "cup.and.saucer"

    private let prefs: Preferences
    private let assertion = WakeAssertion()
    private let power = PowerMonitor()
    private var session: WakeSession?
    private var latestPower: PowerSource = .unknown
    private var endTimer: Timer?
    private var tickTimer: Timer?
    private var cancellables: Set<AnyCancellable> = []

    /// Fires when the menu-bar suffix should be redrawn. The host's delegate sets it.
    var onStatusChange: (() -> Void)?

    init(prefs: Preferences) {
        self.prefs = prefs
        super.init()
    }

    var statusMenuTitle: String? {
        guard let session, session.isActive(at: Date()) else { return "Keep Awake" }
        return "Keep Awake · \(WakeLabel.short(remaining: session.remaining(at: Date())))"
    }

    /// `42m`, `1h 5m`, `< 1m`, or `On`. Empty when no session is running.
    func menuBarSuffix(at now: Date = Date()) -> String {
        guard let session, session.isActive(at: now) else { return "" }
        return WakeLabel.short(remaining: session.remaining(at: now))
    }

    func start() {
        power.onChange = { [weak self] source in
            self?.powerChanged(source)
        }
        power.start()
        prefs.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.preferencesChanged() }
            .store(in: &cancellables)
    }

    func prepareForTermination() {
        endSession()
        power.stop()
    }

    func settingsView() -> AnyView {
        AnyView(CaffeineSettingsView(prefs: prefs))
    }

    func installHotKeys(into center: HotKeyCenter) {
        guard prefs.caffeineShortcutsEnabled else { return }
        center.register(prefs.caffeineShortcut.character, modifiers: prefs.caffeineShortcut.carbonModifiers) { [weak self] in
            self?.toggle()
        }
    }

    func menuItems() -> [NSMenuItem] {
        let active = session?.isActive(at: Date()) == true
        var items: [NSMenuItem] = WakePreset.all.map { preset in
            durationItem(preset.title, length: preset.length, key: !active && preset.minutes == 60)
        }
        items.append(durationItem("Custom Duration…", length: nil, action: #selector(askCustom), key: false))
        items.append(durationItem("Until I Turn It Off", length: .indefinite, key: false))
        items.append(.separator())
        let off = NSMenuItem(
            title: turnOffTitle(),
            action: #selector(turnOff),
            keyEquivalent: active && prefs.caffeineShortcutsEnabled ? prefs.caffeineShortcut.key : ""
        )
        off.keyEquivalentModifierMask = prefs.caffeineShortcut.modifierFlags
        off.target = self
        off.isEnabled = active
        items.append(off)
        return items
    }

    private func durationItem(
        _ title: String,
        length: WakeLength?,
        action: Selector = #selector(startLength(_:)),
        key: Bool
    ) -> NSMenuItem {
        let item = NSMenuItem(
            title: title,
            action: action,
            keyEquivalent: key && prefs.caffeineShortcutsEnabled ? prefs.caffeineShortcut.key : ""
        )
        item.keyEquivalentModifierMask = prefs.caffeineShortcut.modifierFlags
        item.target = self
        if let length {
            item.representedObject = lengthToken(length)
            item.state = isCurrent(length) ? .on : .off
        } else if isCustomActive() {
            item.state = .on
        }
        return item
    }

    @objc private func startLength(_ sender: NSMenuItem) {
        guard let token = sender.representedObject as? String else { return }
        if token == "indefinite" {
            begin(.indefinite)
        } else if let minutes = Int(token), let length = WakeLength.from(minutes: minutes) {
            begin(length)
        }
    }

    @objc private func askCustom() {
        DispatchQueue.main.async { [weak self] in
            self?.presentCustomDuration()
        }
    }

    @objc private func turnOff() {
        endSession()
    }

    private func toggle() {
        if session?.isActive(at: Date()) == true {
            endSession()
        } else {
            begin(.shortcut)
        }
    }

    private func begin(_ length: WakeLength) {
        if PowerGuard.endReason(
            previous: nil,
            current: latestPower,
            stopOnLowBattery: prefs.caffeineStopsOnLowBattery,
            stopOnUnplug: prefs.caffeineStopsOnUnplug
        ) != nil {
            NSSound.beep()
            return
        }
        endTimer?.invalidate()
        tickTimer?.invalidate()
        session = WakeSession(startedAt: Date(), length: length, keepsScreenOn: prefs.caffeineKeepsScreenOn)
        guard holdAssertion() else {
            session = nil
            NSSound.beep()
            onStatusChange?()
            return
        }
        scheduleTimers()
        onStatusChange?()
    }

    private func endSession() {
        session = nil
        assertion.release()
        endTimer?.invalidate()
        tickTimer?.invalidate()
        endTimer = nil
        tickTimer = nil
        onStatusChange?()
    }

    private func holdAssertion() -> Bool {
        guard let session else { return false }
        let held = assertion.hold(
            keepsScreenOn: session.keepsScreenOn,
            timeout: session.assertionTimeout(at: Date())
        )
        if !held { Log.caffeine.error("Session did not start") }
        return held
    }

    private func scheduleTimers() {
        endTimer?.invalidate()
        tickTimer?.invalidate()
        guard let session else { return }
        guard let end = session.endsAt() else { return }
        let tick = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.onStatusChange?() }
        }
        tick.tolerance = 1
        RunLoop.main.add(tick, forMode: .common)
        tickTimer = tick
        let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.endSession() }
        }
        RunLoop.main.add(timer, forMode: .common)
        endTimer = timer
    }

    private func powerChanged(_ source: PowerSource) {
        let previous = latestPower
        latestPower = source
        guard session != nil else { return }
        guard PowerGuard.endReason(
            previous: previous,
            current: source,
            stopOnLowBattery: prefs.caffeineStopsOnLowBattery,
            stopOnUnplug: prefs.caffeineStopsOnUnplug
        ) != nil else { return }
        endSession()
    }

    /// Screen-on applies immediately. Turning on the battery stop ends a session
    /// that is already under 20%. Turning on unplug does not: there was no transition.
    private func preferencesChanged() {
        guard var session else { return }
        if session.keepsScreenOn != prefs.caffeineKeepsScreenOn {
            session.keepsScreenOn = prefs.caffeineKeepsScreenOn
            self.session = session
            if !holdAssertion() { endSession() }
        }
        if PowerGuard.endReason(
            previous: nil,
            current: latestPower,
            stopOnLowBattery: prefs.caffeineStopsOnLowBattery,
            stopOnUnplug: false
        ) != nil {
            endSession()
        }
    }

    private func presentCustomDuration() {
        let alert = NSAlert()
        alert.messageText = "Keep awake for how many minutes?"
        alert.informativeText = "From 1 to 1,440 (24 hours)."
        alert.addButton(withTitle: "Start")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        field.placeholderString = "Minutes"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let length = WakeLength.parse(field.stringValue) else {
            NSSound.beep()
            return
        }
        begin(length)
    }

    private func turnOffTitle() -> String {
        guard let suffix = menuBarSuffix().nilIfEmpty else { return "Turn Off" }
        return "Turn Off · \(suffix)"
    }

    private func isCustomActive() -> Bool {
        guard let session, session.isActive(at: Date()), case .minutes(let minutes) = session.length else { return false }
        return !WakePreset.all.contains { $0.minutes == minutes }
    }

    private func isCurrent(_ length: WakeLength) -> Bool {
        guard let session, session.isActive(at: Date()) else { return false }
        return session.length == length
    }

    private func lengthToken(_ length: WakeLength) -> String {
        switch length {
        case .indefinite: "indefinite"
        case .minutes(let minutes): String(minutes)
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
