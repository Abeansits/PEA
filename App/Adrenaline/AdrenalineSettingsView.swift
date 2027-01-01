import PEACore
import SwiftUI

struct AdrenalineSettingsView: View {
    @ObservedObject var prefs: Preferences

    private var reserved: [AppShortcut] {
        [
            prefs.historyShortcut,
            prefs.pasteShortcut,
            prefs.pasteShortcut.addingOption(),
            prefs.textActionShortcut,
            prefs.dictationShortcut,
            prefs.keyMapShortcut,
        ] + WindowShortcut.letterShortcuts
    }

    var body: some View {
        Form {
            Section {
                Picker("Default duration", selection: $prefs.adrenalineDefaultLength) {
                    ForEach(WakePreset.all, id: \.minutes) { preset in
                        Text(preset.title).tag(preset.length)
                    }
                    Text("Until I Turn It Off").tag(WakeLength.indefinite)
                }
                Toggle("Adrenaline shortcut", isOn: $prefs.adrenalineShortcutsEnabled)
                ShortcutField(title: "Start or stop", shortcut: $prefs.adrenalineShortcut, reserved: reserved) {
                    prefs.isCapturingShortcut = $0
                }
            } footer: {
                Text("The shortcut starts the default duration, or ends the session that's running. The Adrenaline menu works with the shortcut off. Quitting PEA ends the session.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Keep the screen on", isOn: $prefs.adrenalineKeepsScreenOn)
                Toggle("End at 20% battery", isOn: $prefs.adrenalineStopsOnLowBattery)
                Toggle("End when the power adapter unplugs", isOn: $prefs.adrenalineStopsOnUnplug)
            } footer: {
                Text("With the screen allowed to sleep, the Mac stays awake and the display follows its normal timer. 20% applies only on battery. Unplug ends a session only when power goes from the adapter to the battery, so starting one on battery still works.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 420)
    }
}
