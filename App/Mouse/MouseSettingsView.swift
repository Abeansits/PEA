import AppKit
import Combine
import PEACore
import SwiftUI

struct MouseSettingsView: View {
    @ObservedObject var prefs: Preferences
    /// Whether the button tap is running. Read on a timer: it starts on its
    /// own once Accessibility is allowed.
    let isTapInstalled: () -> Bool

    @State private var tapInstalled = false
    @State private var canPostKeys = Paster.canPostEvents

    private let refresh = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                Toggle("Remap mouse buttons", isOn: $prefs.mouseButtonsEnabled)
                LabeledContent("Catching button clicks") {
                    if prefs.mouseButtonsEnabled {
                        status(tapInstalled) {
                            WindowManager.requestAccess()
                            Paster.openAccessibilitySettings()
                        }
                    } else {
                        Text("Off").foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Sending keystrokes") {
                    status(canPostKeys) {
                        Paster.requestAccess()
                        Paster.openAccessibilitySettings()
                    }
                }
            } footer: {
                Text("PEA catches only the buttons below, never the keyboard, left or right clicks, or scrolling. That needs the Accessibility permission. Switch remapping off when a game or app wants the raw buttons; the menu bar's Mouse menu has the same switch.")
                    .foregroundStyle(.secondary)
            }

            Section {
                picker(.back, selection: $prefs.mouseBackButtonAction)
                picker(.forward, selection: $prefs.mouseForwardButtonAction)
                picker(.middle, selection: $prefs.mouseMiddleButtonAction)
            } header: {
                Text("Buttons")
            } footer: {
                Text("Back and Forward send ⌘[ and ⌘], which Safari, Chrome, Firefox, Finder and most apps with a history understand. Leave alone passes the click through. The thumb (gesture) button on Logitech MX mice talks Logitech's own protocol and isn't supported.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 440)
        .onAppear(perform: update)
        .onReceive(refresh) { _ in update() }
    }

    private func update() {
        tapInstalled = isTapInstalled()
        canPostKeys = Paster.canPostEvents
    }

    private func picker(_ button: MouseButton, selection: Binding<MouseButtonAction>) -> some View {
        Picker(button.title, selection: selection) {
            ForEach(MouseButtonAction.allCases, id: \.self) { action in
                Text(action.title).tag(action)
            }
        }
    }

    private func status(_ allowed: Bool, allow: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Image(systemName: allowed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(allowed ? .green : .orange)
            Text(allowed ? "Allowed" : "Needs permission")
            if !allowed {
                Button("Allow…", action: allow)
            }
        }
    }
}
