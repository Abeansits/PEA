import AppKit
import Combine

@MainActor
final class PEAHost: NSObject, NSMenuDelegate {
    let clipboard: ClipboardTool
    let windows: WindowTool
    let textActions: TextActionTool
    let dictation: DictationTool
    let mouse: MouseTool
    let adrenaline: AdrenalineTool
    let tools: [any PEATool]
    let hotKeys = HotKeyCenter()

    private lazy var keyMap = KeyMapController(
        prefs: prefs,
        items: { [weak self] in
            let menu = NSMenu()
            self?.menuNeedsUpdate(menu)
            return menu.items
        },
        landingFrame: { [weak self] in self?.windows.landingFrame(for: $0) }
    )

    private let prefs: Preferences
    private var cancellables: Set<AnyCancellable> = []
    weak var appDelegate: AppDelegate?

    override init() {
        let prefs = Preferences.shared
        self.prefs = prefs
        let clipboard = ClipboardTool(prefs: prefs)
        let windows = WindowTool(prefs: prefs)
        let textActions = TextActionTool(prefs: prefs, clipboard: clipboard)
        let mouse = MouseTool(prefs: prefs)
        self.clipboard = clipboard
        self.windows = windows
        let dictation = DictationTool(prefs: prefs, clipboard: clipboard)
        let adrenaline = AdrenalineTool(prefs: prefs)
        self.textActions = textActions
        self.dictation = dictation
        self.mouse = mouse
        self.adrenaline = adrenaline
        self.tools = [clipboard, windows, textActions, dictation, adrenaline, mouse]
        super.init()
    }

    func start() {
        clipboard.start()
        windows.start()
        textActions.start()
        dictation.start()
        adrenaline.start()
        mouse.start()
        keyMap.onOpenChange = { [weak self] in self?.bindHotKeys() }
        bindHotKeys()
        observePreferences()
    }

    func prepareForTermination() {
        adrenaline.prepareForTermination()
        dictation.prepareForTermination()
        clipboard.prepareForTermination()
    }

    func handleRemoteNotification() {
        clipboard.handleRemoteNotification()
    }

    /// Installed in tool-list order, so on shared keys Clipboard beats
    /// Windows, both beat Text Actions, all three beat Dictation, all
    /// four beat Adrenaline, and all five beat Mouse. The key map comes last.
    private func bindHotKeys() {
        hotKeys.unregisterAll()
        guard !prefs.isCapturingShortcut else { return }
        // ⌃⌥ is often still down when the next key lands. With the other
        // shortcuts installed, ⌃⌥P then D would be Left Third, not Dictation.
        guard !keyMap.isOpen else { return }
        clipboard.installHotKeys(into: hotKeys)
        windows.installHotKeys(into: hotKeys)
        textActions.installHotKeys(into: hotKeys)
        dictation.installHotKeys(into: hotKeys)
        adrenaline.installHotKeys(into: hotKeys)
        mouse.installHotKeys(into: hotKeys)
        guard prefs.keyMapShortcutEnabled else { return }
        let shortcut = prefs.keyMapShortcut
        hotKeys.register(shortcut.character, modifiers: shortcut.carbonModifiers) { [weak self] in
            self?.keyMap.toggle()
        }
    }

    private func observePreferences() {
        // @Published fires before the new value is stored; read it on the next turn.
        Publishers.Merge(
            prefs.objectWillChange.map { _ in () },
            prefs.$isCapturingShortcut.dropFirst().map { _ in () }
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] in self?.bindHotKeys() }
        .store(in: &cancellables)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for tool in tools where tool.statusMenuTitle == nil {
            for item in tool.menuItems() {
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Tools"))
        for tool in tools {
            guard let title = tool.statusMenuTitle else { continue }
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let submenu = NSMenu()
            for item in tool.menuItems() {
                submenu.addItem(item)
            }
            parent.submenu = submenu
            menu.addItem(parent)
        }
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(AppDelegate.showSettings), keyEquivalent: ",")
        settings.target = appDelegate
        menu.addItem(settings)
        let update = NSMenuItem(
            title: Updater.shared.menuTitle,
            action: #selector(AppDelegate.checkOrInstallUpdate),
            keyEquivalent: ""
        )
        update.target = appDelegate
        update.isEnabled = !Updater.shared.isBusy
        menu.addItem(update)
        let quit = NSMenuItem(title: "Quit PEA", action: #selector(AppDelegate.quit), keyEquivalent: "q")
        quit.target = appDelegate
        menu.addItem(quit)
    }
}
