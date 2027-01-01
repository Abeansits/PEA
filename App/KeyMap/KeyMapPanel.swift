import AppKit
import Carbon.HIToolbox
import PEACore
import SwiftUI

/// One tile: an action, or a tool that opens its own page.
struct KeyMapEntry: Identifiable {
    let id: Int
    let title: String
    let key: Character?
    /// What the tile runs. Nil for a tool's tile.
    let item: NSMenuItem?
    let page: [NSMenuItem]
    let isEnabled: Bool
    let isOn: Bool

    /// Built from the status menu's own items, so the two can't drift apart.
    @MainActor
    static func entries(from items: [NSMenuItem]) -> [KeyMapEntry] {
        let shown = items.filter { item in
            !item.isSeparatorItem && !item.isSectionHeader
                // One stray letter shouldn't be able to quit PEA.
                && item.action != #selector(AppDelegate.quit)
        }
        let keys = KeyMapLayout.keys(for: shown.map(\.title))
        return shown.enumerated().map { index, item in
            let page = item.submenu?.items ?? []
            // A page with a single tile would only cost a keystroke.
            let only = page.count == 1 ? page[0] : nil
            let action = item.submenu == nil ? item : only
            return KeyMapEntry(
                id: index,
                title: action?.title ?? item.title,
                key: keys[index],
                item: action,
                page: action == nil ? page : [],
                isEnabled: action.map { $0.action != nil && $0.isEnabled } ?? true,
                isOn: action?.state == .on
            )
        }
    }
}

@MainActor
final class KeyMapModel: ObservableObject {
    @Published private(set) var entries: [KeyMapEntry] = []
    @Published private(set) var selection = 0
    /// The open tool's name. Nil on the first page.
    @Published private(set) var pageTitle: String?

    private var root: [KeyMapEntry] = []
    private var rootSelection = 0

    var selected: KeyMapEntry? { entries.indices.contains(selection) ? entries[selection] : nil }

    func reset(to items: [NSMenuItem]) {
        root = KeyMapEntry.entries(from: items)
        entries = root
        selection = 0
        pageTitle = nil
    }

    func open(_ entry: KeyMapEntry) {
        rootSelection = entry.id
        entries = KeyMapEntry.entries(from: entry.page)
        selection = 0
        pageTitle = entry.title
    }

    /// False when there is no page to go back to.
    func goBack() -> Bool {
        guard pageTitle != nil else { return false }
        entries = root
        selection = rootSelection
        pageTitle = nil
        return true
    }

    func move(_ direction: KeyMapLayout.Direction) {
        guard !entries.isEmpty else { return }
        selection = KeyMapLayout.move(selection, direction, count: entries.count)
    }

    func entry(for key: Character) -> KeyMapEntry? {
        entries.first { $0.key == key }
    }
}

/// The key map: a panel that shows every PEA action with the one key that
/// runs it, opened by a single global shortcut.
@MainActor
final class KeyMapController {
    /// The host stands the other shortcuts down while the map is open.
    var onOpenChange: (() -> Void)?
    private(set) var isOpen = false

    private let panel = FloatingPanel()
    private let model = KeyMapModel()
    private let preview = SnapPreview()
    private let prefs: Preferences
    private let items: () -> [NSMenuItem]
    private let landingFrame: (NSMenuItem) -> CGRect?
    private var keyMonitor: Any?
    /// Picked once per opening, so the map stays put between pages.
    private var screen: NSScreen?

    /// `landingFrame` says where a menu item would put the focused window,
    /// in Accessibility coordinates. Nil for anything else.
    init(
        prefs: Preferences,
        items: @escaping () -> [NSMenuItem],
        landingFrame: @escaping (NSMenuItem) -> CGRect?
    ) {
        self.prefs = prefs
        self.items = items
        self.landingFrame = landingFrame
        let host = NSHostingView(rootView: KeyMapView(model: model) { [weak self] in self?.choose($0) })
        host.wantsLayer = true
        host.layer?.backgroundColor = .clear
        host.layer?.cornerRadius = KeyMapView.cornerRadius
        host.layer?.masksToBounds = true
        // The panel is sized by hand, to keep its bottom edge still.
        host.sizingOptions = []
        panel.contentView = host
        // Above the landing preview, which floats too.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel.onResignKey = { [weak self] in self?.close() }
    }

    func toggle() {
        isOpen ? close() : open()
    }

    private func open() {
        isOpen = true
        model.reset(to: items())
        screen = WindowManager.focusedScreen() ?? Self.screenUnderPointer()
        layOut()
        panel.makeKeyAndOrderFront(nil)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return MainActor.assumeIsolated { self.handle(event) } ? nil : event
        }
        onOpenChange?()
    }

    private func close() {
        guard isOpen else { return }
        isOpen = false
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        preview.hide()
        panel.orderOut(nil)
        onOpenChange?()
    }

    private func choose(_ entry: KeyMapEntry) {
        guard let item = entry.item else {
            model.open(entry)
            pageChanged()
            return
        }
        guard entry.isEnabled, let action = item.action else {
            NSSound.beep()
            return
        }
        close()
        // The app you were in needs a moment to get keyboard focus back.
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            NSApp.sendAction(action, to: item.target, from: item)
        }
    }

    private func goBack() {
        if model.goBack() {
            pageChanged()
        } else {
            close()
        }
    }

    private func pageChanged() {
        layOut()
        updatePreview()
    }

    private func updatePreview() {
        if let item = model.selected?.item, let frame = landingFrame(item) {
            preview.show(frame)
        } else {
            preview.hide()
        }
    }

    private static func screenUnderPointer() -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.screens.first
    }

    private func layOut() {
        guard let visible = screen?.visibleFrame else { return }
        let size = KeyMapView.size(for: model.entries.count)
        panel.setFrame(
            NSRect(x: visible.midX - size.width / 2, y: visible.minY + 28, width: size.width, height: size.height),
            display: true
        )
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard panel.isKeyWindow else { return false }
        // The host takes the global shortcut back while the map is open, so it
        // arrives here as an ordinary key.
        if AppShortcut(event: event) == prefs.keyMapShortcut {
            if !event.isARepeat { close() }
            return true
        }
        // ⌃ and ⌥ may still be down from the shortcut that opened the map.
        guard !event.modifierFlags.contains(.command) else { return false }
        switch Int(event.keyCode) {
        case kVK_LeftArrow: move(.left)
        case kVK_RightArrow: move(.right)
        case kVK_UpArrow: move(.up)
        case kVK_DownArrow: move(.down)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if !event.isARepeat, let entry = model.selected { choose(entry) }
        case kVK_Escape, kVK_Delete:
            goBack()
        default:
            // A held key would open a page and then run something on it.
            guard !event.isARepeat else { return true }
            guard let key = event.charactersIgnoringModifiers?.lowercased().first,
                  let entry = model.entry(for: key)
            else {
                NSSound.beep()
                return true
            }
            choose(entry)
        }
        return true
    }

    private func move(_ direction: KeyMapLayout.Direction) {
        model.move(direction)
        updatePreview()
    }
}

// MARK: - View

struct KeyMapView: View {
    @ObservedObject var model: KeyMapModel
    let onChoose: (KeyMapEntry) -> Void

    static let cornerRadius: CGFloat = 18
    private static let width: CGFloat = 860
    private static let padding: CGFloat = 16
    private static let headerHeight: CGFloat = 20
    private static let headerGap: CGFloat = 12
    private static let tileHeight: CGFloat = 56
    private static let tileGap: CGFloat = 8

    static func size(for count: Int) -> CGSize {
        let rows = CGFloat(max(1, KeyMapLayout.rows(for: count)))
        let grid = rows * tileHeight + (rows - 1) * tileGap
        return CGSize(width: width, height: padding * 2 + headerHeight + headerGap + grid)
    }

    private var rows: [[KeyMapEntry]] {
        let columns = KeyMapLayout.columns(for: model.entries.count)
        return stride(from: 0, to: model.entries.count, by: columns).map {
            Array(model.entries[$0..<min($0 + columns, model.entries.count)])
        }
    }

    var body: some View {
        let size = Self.size(for: model.entries.count)
        let columns = CGFloat(KeyMapLayout.columns(for: model.entries.count))
        let tileWidth = (size.width - Self.padding * 2 - Self.tileGap * (columns - 1)) / columns
        VStack(alignment: .leading, spacing: Self.headerGap) {
            HStack {
                Text(model.pageTitle ?? "PEA").fontWeight(.semibold)
                Spacer()
                Text("Press a key, or arrows and ↩. Esc \(model.pageTitle == nil ? "closes" : "goes back").")
                    .foregroundStyle(.secondary)
            }
            .frame(height: Self.headerHeight)
            VStack(alignment: .leading, spacing: Self.tileGap) {
                ForEach(rows, id: \.first?.id) { row in
                    HStack(spacing: Self.tileGap) {
                        ForEach(row) { entry in
                            KeyMapTile(entry: entry, isSelected: entry.id == model.selection) { onChoose(entry) }
                                .frame(width: tileWidth, height: Self.tileHeight)
                        }
                    }
                }
            }
        }
        .padding(Self.padding)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
    }
}

private struct KeyMapTile: View {
    let entry: KeyMapEntry
    let isSelected: Bool
    let onChoose: () -> Void

    var body: some View {
        Button(action: onChoose) {
            HStack(spacing: 9) {
                Text(entry.key.map { String($0).uppercased() } ?? "")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(
                        isSelected ? Color.white.opacity(0.25) : Color.primary.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                Text(entry.title)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if entry.isOn {
                    Image(systemName: "checkmark").font(.caption.weight(.semibold))
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(isSelected ? .white : .primary)
            .opacity(entry.isEnabled ? 1 : 0.4)
            .background(
                isSelected ? Color.accentColor : Color.primary.opacity(0.06),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityLabel(entry.title)
    }
}
