import AppKit
import PEACore
import SwiftUI
import UniformTypeIdentifiers

struct ClipboardSettingsView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var sync: CloudSync
    let onClearHistory: () -> Void

    @State private var accessibilityGranted = Paster.canPostEvents

    var body: some View {
        Form {
            Section {
                Toggle("Clipboard shortcuts", isOn: $prefs.clipboardShortcutsEnabled)
                ShortcutField(title: "Show history & search", shortcut: $prefs.historyShortcut, reserved: [prefs.pasteShortcut, prefs.pasteShortcut.addingOption(), prefs.textActionShortcut, prefs.dictationShortcut, prefs.adrenalineShortcut, prefs.keyMapShortcut]) {
                    prefs.isCapturingShortcut = $0
                }
                ShortcutField(title: "Paste & pop from stack", shortcut: $prefs.pasteShortcut, reserved: [prefs.historyShortcut, prefs.textActionShortcut, prefs.dictationShortcut, prefs.adrenalineShortcut, prefs.keyMapShortcut]) {
                    prefs.isCapturingShortcut = $0
                }
                LabeledContent("Paste with style") {
                    Text(prefs.pasteShortcut.addingOption() == prefs.pasteShortcut
                         ? "⌥↩ in the history panel"
                         : prefs.pasteShortcut.addingOption().symbols)
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Pick item in history", value: "⌘1 … ⌘9, ↩")
                LabeledContent("Pin or unpin in history", value: "⌘P")
                Text("Click a shortcut, then type a new one. It needs ⌘, ⌥, or ⌃.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Shortcuts")
            } footer: {
                Text("The menu bar's history and paste items work with the shortcuts off.")
                    .foregroundStyle(.secondary)
            }

            Section("Pasting") {
                Picker("\(prefs.pasteShortcut.symbols) pastes", selection: $prefs.pasteOrder) {
                    Text("Oldest first").tag(PasteOrder.firstInFirstOut)
                    Text("Newest first").tag(PasteOrder.lastInFirstOut)
                }
                Text(prefs.pasteOrder == .firstInFirstOut
                     ? "Copy A, B, C, then paste A, B, C."
                     : "Copy A, B, C, then paste C, B, A.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Paste immediately when picking from history", isOn: $prefs.pasteOnSelect)
                LabeledContent("Paste keystrokes") {
                    HStack(spacing: 6) {
                        Image(systemName: accessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(accessibilityGranted ? .green : .orange)
                        Text(accessibilityGranted ? "Allowed" : "Needs permission")
                        if !accessibilityGranted {
                            Button("Open Settings…") { Paster.openAccessibilitySettings() }
                        }
                    }
                }
            }

            Section {
                Stepper(value: $prefs.historyLimit, in: 50...10_000, step: 50) {
                    LabeledContent("Keep at most", value: "\(prefs.historyLimit) items")
                }
                Picker("Forget items after", selection: $prefs.forgetAfterDays) {
                    Text("Never").tag(0)
                    Text("1 day").tag(1)
                    Text("1 week").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                }
                Toggle("Pause recording", isOn: $prefs.recordingPaused)
                Button("Clear History…", role: .destructive, action: onClearHistory)
            } header: {
                Text("History")
            } footer: {
                Text("Pinned clips don't count toward the limit, aren't forgotten, and survive Clear History. Delete one with ⌘⌫.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("Password-like text", selection: $prefs.secretHandling) {
                    ForEach(SecretHandling.allCases) { Text($0.title).tag($0) }
                }
                if prefs.secretHandling == .keepBriefly {
                    Picker("Forget it after", selection: $prefs.secretTTL) {
                        Text("30 seconds").tag(30.0)
                        Text("1 minute").tag(60.0)
                        Text("5 minutes").tag(300.0)
                    }
                }
                IgnoredAppsEditor(bundleIDs: $prefs.ignoredApps)
            } header: {
                Text("Privacy")
            } footer: {
                Text("Copies that password managers mark as concealed are never recorded. Nothing leaves this Mac except your own iCloud sync, end-to-end encrypted. No analytics.")
                    .foregroundStyle(.secondary)
            }

            Section("iCloud") {
                Toggle("Sync history with my other Macs", isOn: $prefs.syncEnabled)
                LabeledContent("Status") {
                    HStack {
                        Text(sync.status.description).foregroundStyle(.secondary)
                        if prefs.syncEnabled {
                            Button("Sync Now") { sync.syncNow() }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 640)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            accessibilityGranted = Paster.canPostEvents
        }
    }
}

private struct IgnoredAppsEditor: View {
    @Binding var bundleIDs: [String]
    @State private var selection: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Never record copies from")
            List(bundleIDs, id: \.self, selection: $selection) { id in
                let name = Self.displayName(for: id)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                    if name != id {
                        Text(id)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(height: 132)
            HStack(spacing: 8) {
                Button("Add App…", action: addApp)
                Button("Remove") {
                    if let selection { bundleIDs.removeAll { $0 == selection } }
                    selection = nil
                }
                .disabled(selection == nil)
            }
            .controlSize(.small)
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, !bundleIDs.contains(id) {
                bundleIDs.append(id)
            }
        }
    }

    private static func displayName(for bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return bundleID
        }
        return FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
    }
}
