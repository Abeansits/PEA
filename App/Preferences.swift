import Foundation
import PEACore

enum SecretHandling: String, CaseIterable, Identifiable {
    /// Keep in memory for `secretTTL` seconds; never written to disk or synced.
    case keepBriefly
    case neverStore
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .keepBriefly: "Keep briefly in memory, never save or sync"
        case .neverStore: "Never store"
        case .off: "Treat as normal text"
        }
    }
}

@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()

    private let defaults = UserDefaults.standard

    @Published var historyLimit: Int { didSet { defaults.set(historyLimit, forKey: Key.historyLimit) } }
    @Published var pasteOrder: PasteOrder { didSet { defaults.set(pasteOrder.rawValue, forKey: Key.pasteOrder) } }
    @Published var pasteOnSelect: Bool { didSet { defaults.set(pasteOnSelect, forKey: Key.pasteOnSelect) } }
    @Published var syncEnabled: Bool { didSet { defaults.set(syncEnabled, forKey: Key.syncEnabled) } }
    /// 0 = keep until evicted by `historyLimit`.
    @Published var forgetAfterDays: Int { didSet { defaults.set(forgetAfterDays, forKey: Key.forgetAfterDays) } }
    @Published var secretHandling: SecretHandling { didSet { defaults.set(secretHandling.rawValue, forKey: Key.secretHandling) } }
    @Published var secretTTL: TimeInterval { didSet { defaults.set(secretTTL, forKey: Key.secretTTL) } }
    @Published var ignoredApps: [String] { didSet { defaults.set(ignoredApps, forKey: Key.ignoredApps) } }
    @Published var recordingPaused: Bool { didSet { defaults.set(recordingPaused, forKey: Key.recordingPaused) } }
    @Published var historyShortcut: AppShortcut { didSet { store(historyShortcut, key: Key.historyShortcut) } }
    @Published var pasteShortcut: AppShortcut { didSet { store(pasteShortcut, key: Key.pasteShortcut) } }
    @Published var windowShortcutsEnabled: Bool { didSet { defaults.set(windowShortcutsEnabled, forKey: Key.windowShortcutsEnabled) } }
    @Published var windowDragSnapEnabled: Bool { didSet { defaults.set(windowDragSnapEnabled, forKey: Key.windowDragSnapEnabled) } }
    @Published var clipboardShortcutsEnabled: Bool { didSet { defaults.set(clipboardShortcutsEnabled, forKey: Key.clipboardShortcutsEnabled) } }
    @Published var textActionShortcutsEnabled: Bool { didSet { defaults.set(textActionShortcutsEnabled, forKey: Key.textActionShortcutsEnabled) } }
    @Published var textActionShortcut: AppShortcut { didSet { store(textActionShortcut, key: Key.textActionShortcut) } }
    @Published var textActionsShowOnSelect: Bool { didSet { defaults.set(textActionsShowOnSelect, forKey: Key.textActionsShowOnSelect) } }
    /// Ask Chromium browsers and Electron apps to turn on Accessibility, so
    /// the bar can show on selection there too.
    @Published var textActionsSwitchOnApps: Bool { didSet { defaults.set(textActionsSwitchOnApps, forKey: Key.textActionsSwitchOnApps) } }
    @Published var searchEngine: SearchEngine { didSet { defaults.set(searchEngine.rawValue, forKey: Key.searchEngine) } }
    @Published var dictationShortcutsEnabled: Bool { didSet { defaults.set(dictationShortcutsEnabled, forKey: Key.dictationShortcutsEnabled) } }
    @Published var dictationShortcut: AppShortcut { didSet { store(dictationShortcut, key: Key.dictationShortcut) } }
    /// A modifier held on its own instead of `dictationShortcut`. Nil
    /// means the shortcut.
    @Published var dictationHoldKey: HoldKey? { didSet { defaults.set(dictationHoldKey?.rawValue ?? "", forKey: Key.dictationHoldKey) } }
    @Published var dictationRemovesFillers: Bool { didSet { defaults.set(dictationRemovesFillers, forKey: Key.dictationRemovesFillers) } }
    @Published var dictationModelCleanup: Bool { didSet { defaults.set(dictationModelCleanup, forKey: Key.dictationModelCleanup) } }
    /// End each dictation with a space, so the next one doesn't run into it.
    @Published var dictationAddsSpace: Bool { didSet { defaults.set(dictationAddsSpace, forKey: Key.dictationAddsSpace) } }
    @Published var dictationVocabulary: [VocabularyEntry] {
        didSet { defaults.set(try? JSONEncoder().encode(dictationVocabulary), forKey: Key.dictationVocabulary) }
    }
    @Published var mouseButtonsEnabled: Bool { didSet { defaults.set(mouseButtonsEnabled, forKey: Key.mouseButtonsEnabled) } }
    @Published var mouseMiddleButtonAction: MouseButtonAction { didSet { defaults.set(mouseMiddleButtonAction.rawValue, forKey: Key.mouseMiddleButtonAction) } }
    @Published var mouseBackButtonAction: MouseButtonAction { didSet { defaults.set(mouseBackButtonAction.rawValue, forKey: Key.mouseBackButtonAction) } }
    @Published var mouseForwardButtonAction: MouseButtonAction { didSet { defaults.set(mouseForwardButtonAction.rawValue, forKey: Key.mouseForwardButtonAction) } }
    @Published var adrenalineShortcutsEnabled: Bool { didSet { defaults.set(adrenalineShortcutsEnabled, forKey: Key.adrenalineShortcutsEnabled) } }
    @Published var adrenalineShortcut: AppShortcut { didSet { store(adrenalineShortcut, key: Key.adrenalineShortcut) } }
    @Published var adrenalineDefaultLength: WakeLength { didSet { defaults.set(adrenalineDefaultLength.token, forKey: Key.adrenalineDefaultLength) } }
    /// When false, the display may sleep while the Mac stays awake.
    @Published var adrenalineKeepsScreenOn: Bool { didSet { defaults.set(adrenalineKeepsScreenOn, forKey: Key.adrenalineKeepsScreenOn) } }
    @Published var adrenalineStopsOnLowBattery: Bool { didSet { defaults.set(adrenalineStopsOnLowBattery, forKey: Key.adrenalineStopsOnLowBattery) } }
    @Published var adrenalineStopsOnUnplug: Bool { didSet { defaults.set(adrenalineStopsOnUnplug, forKey: Key.adrenalineStopsOnUnplug) } }
    @Published var checkForUpdates: Bool { didSet { defaults.set(checkForUpdates, forKey: Key.checkForUpdates) } }
    @Published var keyMapShortcutEnabled: Bool { didSet { defaults.set(keyMapShortcutEnabled, forKey: Key.keyMapShortcutEnabled) } }
    @Published var keyMapShortcut: AppShortcut { didSet { store(keyMapShortcut, key: Key.keyMapShortcut) } }
    @Published var isCapturingShortcut = false
    /// True once "Keep at most" was saved in this settings domain (changed
    /// in Settings). False means it's the default.
    var hasStoredHistoryLimit: Bool {
        guard let id = Bundle.main.bundleIdentifier else { return true }
        return defaults.persistentDomain(forName: id)?[Key.historyLimit] != nil
    }
    var didPromptForAccessibility: Bool {
        get { defaults.bool(forKey: Key.didPromptForAccessibility) }
        set { defaults.set(newValue, forKey: Key.didPromptForAccessibility) }
    }

    private enum Key {
        static let historyLimit = "historyLimit"
        static let pasteOrder = "pasteOrder"
        static let pasteOnSelect = "pasteOnSelect"
        static let syncEnabled = "syncEnabled"
        static let forgetAfterDays = "forgetAfterDays"
        static let secretHandling = "secretHandling"
        static let secretTTL = "secretTTL"
        static let ignoredApps = "ignoredApps"
        static let recordingPaused = "recordingPaused"
        static let didPromptForAccessibility = "didPromptForAccessibility"
        static let historyShortcut = "historyShortcut"
        static let pasteShortcut = "pasteShortcut"
        static let windowShortcutsEnabled = "windowShortcutsEnabled"
        static let windowDragSnapEnabled = "windowDragSnapEnabled"
        static let clipboardShortcutsEnabled = "clipboardShortcutsEnabled"
        static let textActionShortcutsEnabled = "textActionShortcutsEnabled"
        static let textActionShortcut = "textActionShortcut"
        static let textActionsShowOnSelect = "textActionsShowOnSelect"
        static let textActionsSwitchOnApps = "textActionsSwitchOnApps"
        static let searchEngine = "searchEngine"
        static let dictationShortcutsEnabled = "dictationShortcutsEnabled"
        static let dictationShortcut = "dictationShortcut"
        static let dictationHoldKey = "dictationHoldKey"
        static let dictationRemovesFillers = "dictationRemovesFillers"
        static let dictationModelCleanup = "dictationModelCleanup"
        static let dictationAddsSpace = "dictationAddsSpace"
        static let dictationVocabulary = "dictationVocabulary"
        static let mouseButtonsEnabled = "mouseButtonsEnabled"
        static let mouseMiddleButtonAction = "mouseMiddleButtonAction"
        static let mouseBackButtonAction = "mouseBackButtonAction"
        static let mouseForwardButtonAction = "mouseForwardButtonAction"
        static let adrenalineShortcutsEnabled = "adrenalineShortcutsEnabled"
        static let adrenalineShortcut = "adrenalineShortcut"
        static let adrenalineDefaultLength = "adrenalineDefaultLength"
        static let adrenalineKeepsScreenOn = "adrenalineKeepsScreenOn"
        static let adrenalineStopsOnLowBattery = "adrenalineStopsOnLowBattery"
        static let adrenalineStopsOnUnplug = "adrenalineStopsOnUnplug"
        static let checkForUpdates = "checkForUpdates"
        static let keyMapShortcutEnabled = "keyMapShortcutEnabled"
        static let keyMapShortcut = "keyMapShortcut"
    }

    /// PEA's other shortcuts, for a field that edits the one at `edited`.
    func shortcuts(except edited: KeyPath<Preferences, AppShortcut>) -> [AppShortcut] {
        let all: [KeyPath<Preferences, AppShortcut>] = [
            \.historyShortcut, \.pasteShortcut, \.textActionShortcut,
            \.dictationShortcut, \.adrenalineShortcut, \.keyMapShortcut,
        ]
        let others = all.filter { $0 != edited }.map { self[keyPath: $0] }
        // Paste with style is the paste shortcut plus ⌥.
        return edited == \.pasteShortcut ? others : others + [pasteShortcut.addingOption()]
    }

    private func store(_ shortcut: AppShortcut, key: String) {
        defaults.set(try? JSONEncoder().encode(shortcut), forKey: key)
    }

    private static func loadShortcut(_ key: String, from defaults: UserDefaults, fallback: AppShortcut) -> AppShortcut {
        guard let data = defaults.data(forKey: key),
              let shortcut = try? JSONDecoder().decode(AppShortcut.self, from: data),
              !shortcut.key.isEmpty
        else { return fallback }
        return shortcut
    }

    private static func loadAction(_ key: String, from defaults: UserDefaults, button: MouseButton) -> MouseButtonAction {
        MouseButtonAction(rawValue: defaults.string(forKey: key) ?? "") ?? button.defaultAction
    }

    private init() {
        defaults.register(defaults: [
            Key.historyLimit: ClipHistory.defaultCapacity,
            Key.pasteOrder: PasteOrder.firstInFirstOut.rawValue,
            Key.pasteOnSelect: true,
            Key.syncEnabled: true,
            Key.forgetAfterDays: 0,
            Key.secretHandling: SecretHandling.keepBriefly.rawValue,
            Key.secretTTL: 60.0,
            Key.ignoredApps: SecretDetector.defaultIgnoredApps,
            Key.recordingPaused: false,
            Key.windowShortcutsEnabled: true,
            Key.windowDragSnapEnabled: true,
            Key.clipboardShortcutsEnabled: true,
            Key.textActionShortcutsEnabled: true,
            Key.textActionsShowOnSelect: true,
            Key.textActionsSwitchOnApps: true,
            Key.searchEngine: SearchEngine.duckDuckGo.rawValue,
            Key.dictationShortcutsEnabled: true,
            Key.dictationRemovesFillers: true,
            Key.dictationModelCleanup: false,
            Key.dictationAddsSpace: true,
            Key.mouseButtonsEnabled: true,
            Key.mouseMiddleButtonAction: MouseButton.middle.defaultAction.rawValue,
            Key.mouseBackButtonAction: MouseButton.back.defaultAction.rawValue,
            Key.mouseForwardButtonAction: MouseButton.forward.defaultAction.rawValue,
            Key.adrenalineShortcutsEnabled: true,
            Key.adrenalineKeepsScreenOn: true,
            Key.adrenalineStopsOnLowBattery: false,
            Key.adrenalineStopsOnUnplug: false,
            Key.checkForUpdates: true,
            Key.keyMapShortcutEnabled: true,
        ])
        historyLimit = defaults.integer(forKey: Key.historyLimit)
        pasteOrder = PasteOrder(rawValue: defaults.string(forKey: Key.pasteOrder) ?? "") ?? .firstInFirstOut
        pasteOnSelect = defaults.bool(forKey: Key.pasteOnSelect)
        syncEnabled = defaults.bool(forKey: Key.syncEnabled)
        forgetAfterDays = defaults.integer(forKey: Key.forgetAfterDays)
        secretHandling = SecretHandling(rawValue: defaults.string(forKey: Key.secretHandling) ?? "") ?? .keepBriefly
        secretTTL = defaults.double(forKey: Key.secretTTL)
        ignoredApps = defaults.stringArray(forKey: Key.ignoredApps) ?? SecretDetector.defaultIgnoredApps
        recordingPaused = defaults.bool(forKey: Key.recordingPaused)
        historyShortcut = Self.loadShortcut(Key.historyShortcut, from: defaults, fallback: .showHistory)
        pasteShortcut = Self.loadShortcut(Key.pasteShortcut, from: defaults, fallback: .pasteNext)
        windowShortcutsEnabled = defaults.bool(forKey: Key.windowShortcutsEnabled)
        windowDragSnapEnabled = defaults.bool(forKey: Key.windowDragSnapEnabled)
        clipboardShortcutsEnabled = defaults.bool(forKey: Key.clipboardShortcutsEnabled)
        textActionShortcutsEnabled = defaults.bool(forKey: Key.textActionShortcutsEnabled)
        textActionShortcut = Self.loadShortcut(Key.textActionShortcut, from: defaults, fallback: .textActions)
        textActionsShowOnSelect = defaults.bool(forKey: Key.textActionsShowOnSelect)
        textActionsSwitchOnApps = defaults.bool(forKey: Key.textActionsSwitchOnApps)
        searchEngine = SearchEngine(rawValue: defaults.string(forKey: Key.searchEngine) ?? "") ?? .duckDuckGo
        dictationShortcutsEnabled = defaults.bool(forKey: Key.dictationShortcutsEnabled)
        dictationShortcut = Self.loadShortcut(Key.dictationShortcut, from: defaults, fallback: .dictation)
        dictationHoldKey = HoldKey(rawValue: defaults.string(forKey: Key.dictationHoldKey) ?? "")
        dictationRemovesFillers = defaults.bool(forKey: Key.dictationRemovesFillers)
        dictationModelCleanup = defaults.bool(forKey: Key.dictationModelCleanup)
        dictationAddsSpace = defaults.bool(forKey: Key.dictationAddsSpace)
        dictationVocabulary = defaults.data(forKey: Key.dictationVocabulary)
            .flatMap { try? JSONDecoder().decode([VocabularyEntry].self, from: $0) } ?? []
        mouseButtonsEnabled = defaults.bool(forKey: Key.mouseButtonsEnabled)
        mouseMiddleButtonAction = Self.loadAction(Key.mouseMiddleButtonAction, from: defaults, button: .middle)
        mouseBackButtonAction = Self.loadAction(Key.mouseBackButtonAction, from: defaults, button: .back)
        mouseForwardButtonAction = Self.loadAction(Key.mouseForwardButtonAction, from: defaults, button: .forward)
        adrenalineShortcutsEnabled = defaults.bool(forKey: Key.adrenalineShortcutsEnabled)
        adrenalineShortcut = Self.loadShortcut(Key.adrenalineShortcut, from: defaults, fallback: .adrenaline)
        adrenalineDefaultLength = WakeLength.savedDefault(token: defaults.string(forKey: Key.adrenalineDefaultLength))
        adrenalineKeepsScreenOn = defaults.bool(forKey: Key.adrenalineKeepsScreenOn)
        adrenalineStopsOnLowBattery = defaults.bool(forKey: Key.adrenalineStopsOnLowBattery)
        adrenalineStopsOnUnplug = defaults.bool(forKey: Key.adrenalineStopsOnUnplug)
        checkForUpdates = defaults.bool(forKey: Key.checkForUpdates)
        keyMapShortcutEnabled = defaults.bool(forKey: Key.keyMapShortcutEnabled)
        keyMapShortcut = Self.loadShortcut(Key.keyMapShortcut, from: defaults, fallback: .keyMap)
    }
}
