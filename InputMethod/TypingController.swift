import Carbon
import Cocoa
import InputMethodKit
import PEACore

// Input Method Kit setup follows c0rychu/enput-plus (MIT, see LICENSE-enput-plus).

/// One per text session. macOS creates and drops these freely, so anything that must
/// outlive a session (the model, the panel) is shared.
@objc(PEATypingController)
class PEATypingController: IMKInputController {
    private var composer = TypingComposer()
    /// macOS says a password is being typed somewhere. A variable so the tests can say so too.
    static var secureInput: () -> Bool = { IsSecureEventInputEnabled() }
    static var hasModel: () -> Bool = { TypingModel.missing == nil }
    /// How long an app is kept waiting for a fix.
    static var patience: TimeInterval = 1.5
    private var pane: Rex.Pane?       // in Rex: where this line is being typed
    private static let none = NSRange(location: NSNotFound, length: NSNotFound)

    // MARK: Session

    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        if !TypingPrefs.isOff(in: appID) { LineFixer.shared.wake() }
    }

    override func deactivateServer(_ sender: Any!) {
        commitComposition(sender)
        TypingPanel.shared.hide(evenIfUnread: true)
        super.deactivateServer(sender)
    }

    /// Focus is leaving or the user clicked elsewhere: insert what was typed, now.
    override func commitComposition(_ sender: Any!) {
        run(composer.abandon(), textClient(sender))
    }

    // MARK: Keys

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let event, event.type == .keyDown, let client = textClient(sender) else { return false }
        // Secure input means a password is being typed somewhere: stay out of the way.
        // Without a model there is nothing to offer: type as usual.
        if composer.isEmpty && (TypingPrefs.isOff(in: appID) || Self.secureInput() || !Self.hasModel()) { return false }
        guard let key = Self.key(for: event) else { return false }
        composer.inAgent = appID == Rex.app
        if composer.inAgent, composer.isEmpty, case .text = key {
            pane = Rex.agentPane()
            if pane == nil { return false }
        }
        if composer.isEmpty, case .text = key { LineFixer.shared.wake() }
        composer.enterSends = TypingPrefs.enterSends
        let (handled, effects) = composer.key(key)
        if effects.count == 1, case .askFix(let id, let typed) = effects[0] {
            return fixNow(id, typed, client) { self.finish($0, $1, event, client) }
        }
        return finish(handled, effects, event, client)
    }

    /// Returns whether the key is used up. In Rex the Enter is pressed in the pane itself once the line is there:
    /// an Enter that arrives together with inserted text could get lost, or land before it.
    private func finish(_ handled: Bool, _ effects: [TypingEffect], _ event: NSEvent, _ client: IMKTextInput) -> Bool {
        var line: String?
        for case let effect in effects {
            if case .commitFix(_, let text, _) = effect { line = text }
            if case .commitRaw(let text) = effect { line = text }
        }
        guard !handled, composer.inAgent, let pane, let line, Self.key(for: event) == .enter else {
            run(effects, client)
            return handled
        }
        let at = caret(client), before = Rex.count(line, in: pane)
        run(effects, client)
        let key = event.modifierFlags.contains(.shift) ? "shift+enter" : "enter"
        Rex.press(key, in: pane, after: line, before: before) { sent in
            if !sent { TypingPanel.shared.showNote("not sent yet, press Enter", at: at) }
        }
        return true
    }

    static func key(for event: NSEvent) -> TypingKey? {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let word = mods.contains(.option), line = mods.contains(.command)
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter: return mods.contains(.command) ? .shortcut : .enter
        case kVK_Tab: return mods.isDisjoint(with: [.command, .control]) ? .tab : .shortcut
        case kVK_Escape: return .escape
        case kVK_Delete: return line ? .deleteLine : word ? .deleteWord : .delete
        case kVK_ForwardDelete: return line ? .deleteRest : word ? .deleteWordForward : .deleteForward
        case kVK_LeftArrow: return line ? .start : word ? .wordLeft : .left
        case kVK_RightArrow: return line ? .end : word ? .wordRight : .right
        case kVK_Home, kVK_UpArrow: return .start
        case kVK_End, kVK_DownArrow: return .end
        case kVK_PageUp, kVK_PageDown: return .page
        default: break
        }
        if mods.contains(.control), !mods.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "h": return .delete        // the Emacs-style keys
            case "w": return .deleteWord
            case "u": return .deleteLine
            case "k": return .deleteRest
            case "d": return .deleteForward
            case "a", "p": return .start
            case "e", "n": return .end
            case "b": return .left
            case "f": return .right
            default: return .shortcut
            }
        }
        if mods.contains(.command) { return .shortcut }
        guard let s = event.characters, let u = s.unicodeScalars.first,
              u.value >= 0x20, u.value != 0x7F, !(0xF700...0xF8FF).contains(u.value) else { return nil }
        return .text(s)
    }

    // MARK: Effects

    private func run(_ effects: [TypingEffect], _ client: IMKTextInput?) {
        guard let client else { return }
        var doubted: (typed: String, fixed: String)?
        for effect in effects {
            switch effect {
            case .show(let text, let cursor):
                TypingPanel.shared.hide()
                let n = text.prefix(cursor ?? text.count).utf16.count
                let marked = NSAttributedString(string: text, attributes: [
                    .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: NSColor.secondaryLabelColor,
                    .markedClauseSegment: 0])
                client.setMarkedText(marked, selectionRange: NSRange(location: n, length: 0),
                                     replacementRange: Self.none)
            case .commitRaw(let text):
                TypingPanel.shared.hide()
                client.insertText(text, replacementRange: Self.none)
            case .space:
                // Not at the start of an empty field, e.g. after a click on Send.
                if client.selectedRange().location != 0 { client.insertText(" ", replacementRange: Self.none) }
            case .askFix(let id, let typed):
                ask(id, typed)
            case .commitFix(let typed, let fixed, let unsure):
                let at = caret(client)      // while the line is still there to point at
                client.insertText(fixed, replacementRange: Self.none)
                TypingPanel.shared.hide()
                if unsure && typed != fixed { doubted = (typed, fixed) }
                if typed != fixed, unsure || TypingPrefs.showsEveryFix { TypingPanel.shared.showFix(typed: typed, fixed: fixed, unsure: unsure, at: at) }
            case .check(let r):
                show(r, client)
            case .doubt(let d):
                client.setMarkedText(NSAttributedString(string: d.line, attributes: [
                    .underlineStyle: NSUnderlineStyle.thick.rawValue, .underlineColor: NSColor.systemYellow,
                    .markedClauseSegment: 0]),
                    selectionRange: NSRange(location: d.line.utf16.count, length: 0), replacementRange: Self.none)
                TypingPanel.shared.showDoubt(d, at: caret(client))
            case .kept(let checks):
                TypingPanel.shared.showKept(checks, doubted: doubted, at: caret(client))
            }
        }
    }

    /// The line stays underlined, thicker under the word to check, with the cursor in that word.
    private func show(_ r: TypingRepair, _ client: IMKTextInput) {
        let line = NSMutableAttributedString()
        for (i, part) in [r.before, r.word, r.after].enumerated() where !part.isEmpty {
            line.append(NSAttributedString(string: part, attributes: [
                .underlineStyle: (i == 1 ? NSUnderlineStyle.thick : .single).rawValue,
                .underlineColor: i == 1 ? NSColor.systemYellow : .secondaryLabelColor, .markedClauseSegment: i]))
        }
        let at = r.before.utf16.count
        client.setMarkedText(line, selectionRange: NSRange(location: at + r.word.prefix(r.cursor).utf16.count, length: 0),
                             replacementRange: Self.none)
        TypingPanel.shared.showCheck(r, at: caret(client, at))
    }

    /// The app waits for this key while the model works, so that a good fix and the Enter that asked for it
    /// arrive together, in order. Returns whether the key is used up.
    private func fixNow(_ id: Int, _ typed: String, _ client: IMKTextInput,
                        _ finish: (Bool, [TypingEffect]) -> Bool) -> Bool {
        let reply = LineFixer.shared.fix(typed, wait: Self.patience) { [weak self] in self?.late(id, $0) }
        guard let reply else { return true }
        let (handled, effects) = answer(id, reply, late: false, client)
        return finish(handled, effects)
    }

    private func ask(_ id: Int, _ typed: String) {
        LineFixer.shared.fix(typed) { [weak self] in self?.late(id, $0) }
    }

    /// Too late to pass the Enter on: the line goes in and stays there.
    private func late(_ id: Int, _ reply: LineFixer.Reply) {
        guard let client = textClient(nil), composer.inFlight == id else { return }
        let at = caret(client), wanted = composer.sending
        run(answer(id, reply, late: true, client).effects, client)
        if case .fixed = reply, wanted, composer.isEmpty {
            TypingPanel.shared.showNote("that took a while, so it isn't sent yet", at: at)
        }
    }

    private func answer(_ id: Int, _ reply: LineFixer.Reply, late: Bool, _ client: IMKTextInput) -> (handled: Bool, effects: [TypingEffect]) {
        switch reply {
        case .fixed(let fix):
            LineFixer.shared.wake()     // ready for the next line
            return composer.fixed(id: id, text: fix.text, unsure: fix.unsure, checks: fix.checks, late: late)
        case .unavailable(let why):
            let at = caret(client)
            run(composer.fixed(id: id, text: nil, unsure: false, late: late).effects, client)
            TypingPanel.shared.showNote("\(why), so this is what you typed", at: at)
            return (true, [])
        }
    }

    // MARK: Helpers

    private var appID: String { textClient(nil)?.bundleIdentifier() ?? "" }

    private func textClient(_ sender: Any?) -> IMKTextInput? {
        (sender as? IMKTextInput) ?? (client() as IMKTextInput?)
    }

    /// `index`: characters into the underlined line.
    private func caret(_ client: IMKTextInput, _ index: Int = 0) -> NSRect {
        var rect = NSRect.zero
        _ = client.attributes(forCharacterIndex: index, lineHeightRectangle: &rect)
        return rect
    }

    // MARK: Menu (under the input source icon in the menu bar)

    override func menu() -> NSMenu! {
        let id = appID
        let name = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.localizedName ?? "this app"
        let menu = NSMenu()
        let item = NSMenuItem(title: "Off in \(name)", action: #selector(toggleApp(_:)), keyEquivalent: "")
        item.target = self
        item.state = TypingPrefs.isOff(in: id) ? .on : .off
        menu.addItem(item)
        if id == Rex.app {
            menu.addItem(NSMenuItem(title: "Only in Claude Code and Codex, never in a shell", action: nil, keyEquivalent: ""))
        } else if TypingPrefs.isTerminal(id) {
            // Nothing tells an input method that a sudo or ssh prompt is hiding what you type.
            menu.addItem(NSMenuItem(title: "Careful: passwords typed at a prompt here would show", action: nil, keyEquivalent: ""))
        }
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings(_:)), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)
        return menu
    }

    @objc private func openSettings(_ sender: Any?) {
        // Opening PEA again shows its settings.
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: TypingPrefs.peaID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    @objc private func toggleApp(_ sender: Any?) { TypingPrefs.toggle(appID) }
}
