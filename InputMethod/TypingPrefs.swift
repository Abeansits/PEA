import Cocoa

/// No Backspace's settings. They live in the input method's own defaults, because it is a process of its
/// own and has to read them; PEA writes them there from Settings. This file is in both targets.
///
/// Terminals and code editors start switched off: a password typed at a sudo or ssh prompt would show
/// on screen, and commands and code shouldn't be "fixed" anyway.
enum TypingPrefs {
    private static let suffix = ".inputmethod.NoBackspace"
    private static let ownID = Bundle.main.bundleIdentifier ?? "com.example.pea"
    static let isInputMethod = ownID.hasSuffix(suffix)
    static let peaID = isInputMethod ? String(ownID.dropLast(suffix.count)) : ownID
    static let inputMethodID = peaID + suffix
    static var store = isInputMethod ? UserDefaults.standard : UserDefaults(suiteName: inputMethodID)!
    private static let key = "onInApps"     // [app: Bool], only what the user changed

    /// Enter fixes the line and goes on to the app. Off: it takes a second Enter.
    static var enterSends: Bool {
        get { store.object(forKey: "enterSends") as? Bool ?? true }
        set { store.set(newValue, forKey: "enterSends") }
    }
    /// Show what changed after every fix, not only when in doubt.
    static var showsEveryFix: Bool {
        get { store.bool(forKey: "showsEveryFix") }
        set { store.set(newValue, forKey: "showsEveryFix") }
    }
    /// Apps the user has switched on or off by hand.
    static var chosen: [String: Bool] { store.dictionary(forKey: key) as? [String: Bool] ?? [:] }
    static let rex = "com.superlogical.rex"
    private static let terminals: Set<String> = [
        "com.apple.Terminal", rex, "com.mitchellh.ghostty", "com.googlecode.iterm2",
        "net.kovidgoyal.kitty", "com.github.wez.wezterm", "org.alacritty", "dev.warp.Warp-Stable", "co.zeit.hyper",
    ]
    /// Filed under developer tools, but mostly for writing to.
    private static let chatApps: Set<String> = ["com.anthropic.claudefordesktop", "com.openai.codex"]
    private static var developerTool: [String: Bool] = [:]

    static func isTerminal(_ app: String) -> Bool { terminals.contains(app) }

    static func isOff(in app: String) -> Bool {
        if let on = chosen[app] { return !on }
        if app == rex { return false }      // it looks at what runs in the pane instead
        if isTerminal(app) { return true }
        return !chatApps.contains(app) && isDeveloperTool(app)
    }

    static func toggle(_ app: String) {
        guard !app.isEmpty else { return }
        var apps = chosen
        apps[app] = isOff(in: app)
        store.set(apps, forKey: key)
    }

    /// Catches editors and terminals that aren't listed above.
    private static func isDeveloperTool(_ app: String) -> Bool {
        if let known = developerTool[app] { return known }
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app)
        let category = url.flatMap(Bundle.init(url:))?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
        let answer = category == "public.app-category.developer-tools"
        developerTool[app] = answer
        return answer
    }
}
