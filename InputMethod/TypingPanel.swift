import Cocoa
import PEACore

/// The little note under the line: what changed, or why a key did nothing.
/// One window for the life of the app (macOS 26+ doesn't give window memory back).
final class TypingPanel {
    static let shared = TypingPanel()

    private let panel: NSPanel
    private let label = NSTextField(labelWithString: "")
    private var hideWork: DispatchWorkItem?
    private var stayUntil = Date.distantPast    // a warning isn't wiped by the first key of the next line

    var isShown: Bool { panel.isVisible }
    var text: String { label.stringValue }
    var isKey: Bool { panel.isKeyWindow }

    private init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let back = NSVisualEffectView()
        back.material = .menu
        back.state = .active
        back.wantsLayer = true
        back.layer?.cornerRadius = 8
        back.layer?.masksToBounds = true
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        back.addSubview(label)
        panel.contentView = back
    }

    func showFix(typed: String, fixed: String, unsure: Bool, at rect: NSRect) {
        let out = NSMutableAttributedString()
        if unsure {
            out.append(Self.text("? not sure   ", .systemYellow, 13, .semibold))
        }
        out.append(Self.highlight(typed: typed, fixed: fixed))
        out.append(Self.text("\n" + typed, .secondaryLabelColor, 12))
        show(out, at: rect, seconds: unsure ? 7 : 3, stay: unsure ? 3 : 0)
    }

    /// Stays until the word is settled.
    func showCheck(_ r: TypingRepair, at rect: NSRect) {
        let out = NSMutableAttributedString()
        out.append(Self.text("enter  ", .secondaryLabelColor, 12))
        out.append(Self.text(r.word, .systemGreen, 13, .semibold))
        if r.word != r.other {
            out.append(Self.text("     tab  ", .secondaryLabelColor, 12))
            out.append(Self.text(r.other, .labelColor, 13))
        }
        show(out, at: rect, seconds: nil)
    }

    /// Stays until the line is settled.
    func showDoubt(_ d: TypingDoubt, at rect: NSRect) {
        let out = NSMutableAttributedString()
        out.append(Self.text("not sure   enter  ", .secondaryLabelColor, 12))
        out.append(d.showsTyped ? Self.text(d.typed, .labelColor, 13) : Self.highlight(typed: d.typed, fixed: d.fixed))
        out.append(Self.text("\ntab  ", .secondaryLabelColor, 12))
        out.append(d.showsTyped ? Self.highlight(typed: d.typed, fixed: d.fixed) : Self.text(d.typed, .labelColor, 13))
        show(out, at: rect, seconds: nil)
    }

    /// They were already typing the next line, so nobody asked: say it, and let it stay a while.
    func showKept(_ checks: [TypingCheck], doubted: (typed: String, fixed: String)?, at rect: NSRect) {
        let out = NSMutableAttributedString()
        if let d = doubted {
            out.append(Self.text("? not sure   ", .systemYellow, 13, .semibold))
            out.append(Self.highlight(typed: d.typed, fixed: d.fixed))
            out.append(Self.text("\n" + d.typed, .secondaryLabelColor, 12))
        }
        for c in checks {
            if out.length > 0 { out.append(Self.text("\n", .labelColor, 12)) }
            out.append(Self.text("? kept  ", .systemYellow, 12, .semibold))
            out.append(Self.text(c.typed, .labelColor, 13, .semibold))
            out.append(Self.text("   not  ", .secondaryLabelColor, 12))
            out.append(Self.text(c.guess, .systemGreen, 13))
        }
        show(out, at: rect, seconds: 6, stay: 6)
    }

    func showNote(_ note: String, at rect: NSRect) {
        show(Self.text(note, .secondaryLabelColor, 12), at: rect, seconds: 1.5)
    }

    func hide(evenIfUnread: Bool = false) {
        guard evenIfUnread || Date() >= stayUntil else { return }
        stayUntil = .distantPast
        hideWork?.cancel()
        panel.orderOut(nil)
    }

    /// Changed words in green.
    static func highlight(typed: String, fixed: String) -> NSAttributedString {
        let new = fixed.split(separator: " ").map(String.init)
        let old = typed.split(separator: " ").map(String.init)
        var changed = Set<Int>()
        for case .insert(let i, _, _) in new.difference(from: old) { changed.insert(i) }
        let out = NSMutableAttributedString()
        for (i, word) in new.enumerated() {
            if i > 0 { out.append(text(" ", .labelColor, 13)) }
            out.append(changed.contains(i) ? text(word, .systemGreen, 13, .semibold) : text(word, .labelColor, 13))
        }
        return out
    }

    private static func text(_ s: String, _ color: NSColor, _ size: CGFloat,
                             _ weight: NSFont.Weight = .regular) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [
            .foregroundColor: color, .font: NSFont.systemFont(ofSize: size, weight: weight)])
    }

    private func show(_ content: NSAttributedString, at line: NSRect, seconds: Double?, stay: Double = 0) {
        // No position from the app: stay quiet rather than show up somewhere random.
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(line.origin) }), line != .zero else { return }
        let area = screen.visibleFrame
        stayUntil = Date().addingTimeInterval(stay)
        label.attributedStringValue = content
        let limit = NSSize(width: min(560, area.width - 40), height: 400)
        let size = label.sizeThatFits(limit)
        let frame = NSSize(width: ceil(size.width) + 20, height: ceil(size.height) + 12)
        label.frame = NSRect(x: 10, y: 6, width: ceil(size.width), height: ceil(size.height))
        var y = line.minY - frame.height - 6
        if y < area.minY { y = line.maxY + 6 }
        let x = min(max(line.minX, area.minX + 4), area.maxX - frame.width - 4)
        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: frame), display: true)
        panel.orderFrontRegardless()

        hideWork?.cancel()
        guard let seconds else { return }
        let work = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}
