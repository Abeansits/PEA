import AppKit
import PEACore
import SwiftUI

struct WindowSettingsView: View {
    @ObservedObject var prefs: Preferences

    @State private var trusted = WindowManager.isTrusted
    @State private var systemTiling = Self.systemEdgeTilingIsOn

    var body: some View {
        Form {
            Section {
                Toggle("Window shortcuts", isOn: $prefs.windowShortcutsEnabled)
                Toggle("Snap when dragged to an edge", isOn: $prefs.windowDragSnapEnabled)
                if prefs.windowDragSnapEnabled && systemTiling {
                    Label {
                        Text("macOS tiles dragged windows too. Turn off \"Drag windows to screen edges to tile\" in System Settings → Desktop & Dock, or both will act on the same drag.")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    .font(.callout)
                    Button("Open Desktop & Dock…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                LabeledContent("Moving windows") {
                    HStack(spacing: 6) {
                        Image(systemName: trusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(trusted ? .green : .orange)
                        Text(trusted ? "Allowed" : "Needs permission")
                        if !trusted {
                            Button("Allow…") {
                                WindowManager.requestAccess()
                                Paster.openAccessibilitySettings()
                            }
                        }
                    }
                }
            } footer: {
                Text("Drag a window's title bar to the left or right edge for a half, to the top for the whole screen, into a corner for a quarter, or to the bottom edge for a third. Moving another app's windows needs the Accessibility permission. The menu bar's Move Window menu works even with the shortcuts off.")
                    .foregroundStyle(.secondary)
            }

            ForEach(WindowShortcut.groups, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.shortcuts, id: \.action) { shortcut in
                        LabeledContent(shortcut.action.title) {
                            Text(shortcut.symbols)
                                .font(.body.monospaced())
                                .foregroundStyle(prefs.windowShortcutsEnabled ? .primary : .tertiary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 640)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            trusted = WindowManager.isTrusted
            systemTiling = Self.systemEdgeTilingIsOn
        }
    }

    /// macOS 15 and later tile a window dragged to a screen edge. On by
    /// default, so a missing key means on.
    private static var systemEdgeTilingIsOn: Bool {
        guard #available(macOS 15, *) else { return false }
        let value = CFPreferencesCopyAppValue("EnableTilingByEdgeDrag" as CFString, "com.apple.WindowManager" as CFString)
        return (value as? Bool) ?? true
    }
}
