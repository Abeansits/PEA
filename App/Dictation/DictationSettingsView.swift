import AppKit
import AVFoundation
import PEACore
import SwiftUI

struct DictationSettingsView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var status: DictationStatus
    let refresh: () -> Void
    let download: () -> Void

    @State private var canPostKeys = Paster.canPostEvents
    @State private var modelCleanupAvailable = LanguageCleanup.isAvailable

    /// Keys another PEA shortcut already holds.
    private var reserved: [AppShortcut] {
        [prefs.historyShortcut, prefs.pasteShortcut, prefs.pasteShortcut.addingOption(), prefs.textActionShortcut]
            + WindowShortcut.letterShortcuts
    }

    private var holdHelp: String {
        let common = "speak, and let go: the text is typed where the cursor is. Esc cancels. A quick tap does nothing."
        let change = "To change it, click it, then type a shortcut with ⌘, ⌥ or ⌃, or press one key on its own: Right ⌥, Right ⌘, Right ⌃ or Fn."
        switch prefs.dictationHoldKey {
        case nil:
            return "Hold the shortcut, \(common) \(change)"
        case .function:
            return "Hold Fn on its own, \(common) Fn with another key works as before. Set System Settings → Keyboard → “Press 🌐 key to” to Do Nothing, or macOS acts on the key too. \(change)"
        case let key?:
            return "Hold \(key.label) on its own, \(common) \(key.label) with another key works as before. \(change)"
        }
    }

    var body: some View {
        Form {
            Section {
                Toggle("Dictation shortcut", isOn: $prefs.dictationShortcutsEnabled)
                ShortcutField(
                    title: "Hold to dictate", shortcut: $prefs.dictationShortcut,
                    holdKey: $prefs.dictationHoldKey, reserved: reserved
                ) {
                    prefs.isCapturingShortcut = $0
                }
                Text(holdHelp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Shortcut")
            } footer: {
                Text("The menu bar's Dictation menu works with the shortcut off: Start Dictation, then Stop Dictation.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Remove “um” and “uh”", isOn: $prefs.dictationRemovesFillers)
                Toggle("Fix punctuation and spelling with Apple Intelligence", isOn: $prefs.dictationModelCleanup)
                    .disabled(!modelCleanupAvailable)
                Toggle("Add a space after the text", isOn: $prefs.dictationAddsSpace)
            } header: {
                Text("Cleanup")
            } footer: {
                Text(modelCleanupAvailable
                    ? "Apple Intelligence runs on this Mac and adds about a second. Its version is only used when it kept every word, number and “not”; otherwise the text goes in as you said it."
                    : "Fixing punctuation and spelling needs Apple Intelligence, which is off or not available on this Mac.")
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach($prefs.dictationVocabulary) { $entry in
                    HStack {
                        TextField("Heard", text: $entry.heard, prompt: Text("pool request"))
                        Image(systemName: "arrow.right")
                            .foregroundStyle(.secondary)
                        TextField("Written", text: $entry.written, prompt: Text("pull request"))
                        Button {
                            prefs.dictationVocabulary.removeAll { $0.id == entry.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove")
                    }
                    .labelsHidden()
                }
                Button("Add a Word") {
                    prefs.dictationVocabulary.append(VocabularyEntry(heard: "", written: ""))
                }
            } header: {
                Text("Vocabulary")
            } footer: {
                Text("Names and jargon the recognizer gets wrong. Whole words only, in any capitalization.")
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Speech model") { engineStatus }
                LabeledContent("Microphone") {
                    permission(status.microphone == .authorized) {
                        if status.microphone == .notDetermined {
                            AudioCapture.requestPermission { _ in refresh() }
                        } else {
                            AudioCapture.openMicrophoneSettings()
                        }
                    }
                }
                LabeledContent("Paste keystrokes") {
                    permission(canPostKeys) {
                        Paster.requestAccess()
                        Paster.openAccessibilitySettings()
                    }
                }
            } header: {
                Text("Status")
            } footer: {
                Text("Speech is turned into text on this Mac by Apple's speech model. No audio or text leaves it, and dictated text isn't kept in clipboard history.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 640)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            canPostKeys = Paster.canPostEvents
            modelCleanupAvailable = LanguageCleanup.isAvailable
            refresh()
        }
    }

    @ViewBuilder private var engineStatus: some View {
        switch status.engine {
        case .checking:
            Text("Checking…")
        case .ready:
            label("Ready", ok: true)
        case .needsNewerSystem:
            label("Needs macOS 26 or later", ok: false)
        case .unsupported:
            label("Not available for this language", ok: false)
        case .needsDownload:
            HStack(spacing: 6) {
                label("Not downloaded", ok: false)
                Button("Download", action: download)
            }
        case .downloading(let fraction):
            ProgressView(value: fraction)
                .frame(width: 140)
        }
    }

    private func permission(_ allowed: Bool, allow: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            label(allowed ? "Allowed" : "Needs permission", ok: allowed)
            if !allowed {
                Button("Allow…", action: allow)
            }
        }
    }

    private func label(_ text: String, ok: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? .green : .orange)
            Text(text)
        }
    }
}
