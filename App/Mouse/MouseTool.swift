import AppKit
import Carbon.HIToolbox
import Combine
import PEACore
import SwiftUI

@MainActor
final class MouseTool: NSObject, PEATool {
    let id = "mouse"
    let title = "Mouse"
    let settingsSymbol = "computermouse"
    let statusMenuTitle: String? = "Mouse"

    private let prefs: Preferences
    private let tap = MouseButtonTap()
    private var cancellables: Set<AnyCancellable> = []

    init(prefs: Preferences) {
        self.prefs = prefs
        super.init()
    }

    /// Called by the host after launch. Keeps the tap in step with
    /// "Remap mouse buttons" and the per-button choices.
    func start() {
        tap.onAction = { Self.perform($0) }
        Publishers.CombineLatest3(prefs.$mouseMiddleButtonAction, prefs.$mouseBackButtonAction, prefs.$mouseForwardButtonAction)
            .sink { [weak self] middle, back, forward in
                self?.tap.router.actions = [.middle: middle, .back: back, .forward: forward]
            }
            .store(in: &cancellables)
        prefs.$mouseButtonsEnabled
            .removeDuplicates()
            .sink { [weak self] on in
                guard let self else { return }
                if on {
                    self.tap.start()
                } else {
                    self.tap.stop()
                }
            }
            .store(in: &cancellables)
    }

    func settingsView() -> AnyView {
        AnyView(MouseSettingsView(prefs: prefs) { [weak self] in self?.tap.isInstalled ?? false })
    }

    /// Mouse has no keyboard shortcuts.
    func installHotKeys(into center: HotKeyCenter) {}

    func menuItems() -> [NSMenuItem] {
        let item = NSMenuItem(title: "Remap Mouse Buttons", action: #selector(toggleRemapping), keyEquivalent: "")
        item.state = prefs.mouseButtonsEnabled ? .on : .off
        item.target = self
        return [item]
    }

    @objc private func toggleRemapping() {
        prefs.mouseButtonsEnabled.toggle()
    }

    private static func perform(_ action: MouseButtonAction) {
        guard let keystroke = action.keystroke else { return }
        let code: CGKeyCode?
        switch keystroke.key {
        case .tab:
            code = CGKeyCode(kVK_Tab)
        case .character(let character):
            code = KeyboardLayout.keyCode(for: character) ?? KeyboardLayout.ansiKeyCode(for: character)
        }
        guard let code else {
            NSSound.beep()
            return
        }
        var flags: CGEventFlags = []
        if keystroke.command { flags.insert(.maskCommand) }
        if keystroke.shift { flags.insert(.maskShift) }
        if keystroke.control { flags.insert(.maskControl) }
        Paster.postKey(code, flags: flags)
    }
}
