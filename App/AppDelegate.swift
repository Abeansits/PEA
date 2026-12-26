import AppKit
import PEACore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let host = PEAHost()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        host.appDelegate = self
        setUpStatusItem()
        host.clipboard.onStatusChange = { [weak self] in self?.applyStatusAppearance() }
        host.adrenaline.onStatusChange = { [weak self] in self?.applyStatusAppearance() }
        host.start()
        Updater.shared.checkOnLaunch()
        NSApp.registerForRemoteNotifications() // lets iCloud push changes to us
    }

    func applicationWillTerminate(_ notification: Notification) {
        host.prepareForTermination()
    }

    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        host.handleRemoteNotification()
    }

    /// Opening PEA again, from Finder or the No Backspace input menu.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    @objc func showSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindow.make(tools: host.tools)
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func quit() { NSApp.terminate(nil) }

    @objc func checkOrInstallUpdate() { Updater.shared.perform() }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "paperclip", accessibilityDescription: "PEA")
        item.button?.imagePosition = .imageLeading
        let menu = NSMenu()
        menu.delegate = host
        item.menu = menu
        statusItem = item
    }

    private func applyStatusAppearance() {
        let appearance = host.clipboard.statusAppearance()
        statusItem?.button?.title = WakeLabel.statusItemTitle(
            clipboardTitle: appearance.title,
            suffix: host.adrenaline.menuBarSuffix()
        )
        statusItem?.button?.toolTip = appearance.toolTip
        statusItem?.button?.appearsDisabled = appearance.appearsDisabled
    }
}
