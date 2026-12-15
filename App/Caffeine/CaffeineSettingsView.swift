import SwiftUI

struct CaffeineSettingsView: View {
    @ObservedObject var prefs: Preferences

    private var reserved: [AppShortcut] {
        [
            prefs.historyShortcut,
            prefs.pasteShortcut,
            prefs.pasteShortcut.addingOption(),
            prefs.textActionShortcut,
            prefs.dictationShortcut,
        ] + WindowShortcut.letterShortcuts
    }

    var body: some View {
        Form {
            Section {
                Toggle("Caffeine shortcut", isOn: $prefs.caffeineShortcutsEnabled)
                ShortcutField(title: "Toggle 1 hour", shortcut: $prefs.caffeineShortcut, reserved: reserved) {
                    prefs.isCapturingShortcut = $0
                }
            } footer: {
                Text("The Keep Awake menu works with the shortcut off. Quitting PEA ends the session.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Keep the screen on", isOn: $prefs.caffeineKeepsScreenOn)
                Toggle("End at 20% battery", isOn: $prefs.caffeineStopsOnLowBattery)
                Toggle("End when the power adapter unplugs", isOn: $prefs.caffeineStopsOnUnplug)
            } footer: {
                Text("With the screen allowed to sleep, the Mac stays awake and the display follows its normal timer. 20% applies only on battery. Unplug ends a session only when power goes from the adapter to the battery, so starting one on battery still works.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 360)
    }
}
