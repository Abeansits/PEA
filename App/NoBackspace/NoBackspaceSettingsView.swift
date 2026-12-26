import AppKit
import Combine
import SwiftUI

struct NoBackspaceSettingsView: View {
    private struct Entry: Identifiable {
        let id: String, name: String, icon: NSImage, on: Bool
    }

    @State private var isOn = InputMethodInstaller.isOn
    @State private var isInUse = InputMethodInstaller.isInUse
    @State private var isInstalled = InputMethodInstaller.isInstalled
    @State private var missing = TypingModel.missing
    @State private var problem: String?
    @State private var enterSends = TypingPrefs.enterSends
    @State private var showsEveryFix = TypingPrefs.showsEveryFix
    @State private var apps: [Entry] = []

    private let refresh = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { isOn }, set: turn)) {
                    Text("No Backspace")
                    Text(!isOn ? "Off" : isInUse ? "On, and in use now" : "On. ⌃Space or 🌐 switches to it")
                }
                .disabled(missing != nil && !isOn)
                LabeledContent("Apple's on-device model") {
                    HStack(spacing: 6) {
                        Image(systemName: missing == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(missing == nil ? .green : .orange)
                        Text(missing ?? "Ready")
                    }
                }
                if isInstalled, !isOn {
                    LabeledContent("Still in your Input Methods folder") { Button("Remove") { attempt(InputMethodInstaller.remove) } }
                }
                if let problem { Text(problem).foregroundStyle(.red) }
            } footer: {
                Text("Type without looking back. Your line sits underlined while you type, and Enter fixes the slips and sends it. While it's the keyboard in use, macOS hands it every key you type. The line goes to Apple's model on this Mac, and nothing is saved or sent anywhere.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("Enter", selection: $enterSends) {
                    Text("fixes and sends").tag(true)
                    Text("only fixes, a second Enter sends").tag(false)
                }
                Toggle("Show what changed after every fix", isOn: $showsEveryFix)
            } footer: {
                Text("When it isn't sure, or a link, email or path looks mistyped, it stops first: Enter takes what's shown, Tab swaps back to what you typed. Tab while typing fixes without sending, and Esc keeps the line as typed.")
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(apps) { app in
                    Toggle(isOn: Binding(get: { app.on }, set: { _ in TypingPrefs.toggle(app.id); updateApps() })) {
                        HStack {
                            Image(nsImage: app.icon).resizable().frame(width: 20, height: 20)
                            Text(app.name)
                            if app.id == TypingPrefs.rex { Text("Claude Code and Codex only").foregroundStyle(.secondary) }
                        }
                    }
                }
            } header: {
                Text("Works in")
            } footer: {
                Text("Terminals and code editors start off: commands shouldn't be “fixed”, and a password typed at a prompt would show.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 600)
        .onAppear { update(); updateApps() }
        .onReceive(refresh) { _ in update() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in updateApps() }
        .onChange(of: enterSends) { _, new in TypingPrefs.enterSends = new }
        .onChange(of: showsEveryFix) { _, new in TypingPrefs.showsEveryFix = new }
    }

    private func turn(_ on: Bool) { attempt(on ? InputMethodInstaller.turnOn : InputMethodInstaller.turnOff) }

    private func attempt(_ action: () throws -> Void) {
        do { try action(); problem = nil } catch { problem = error.localizedDescription }
        update()
    }

    private func update() {
        isOn = InputMethodInstaller.isOn
        isInUse = InputMethodInstaller.isInUse
        isInstalled = InputMethodInstaller.isInstalled
        missing = TypingModel.missing
    }

    /// Open apps, and any that were switched by hand.
    private func updateApps() {
        let open = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier)
        apps = Set(open + TypingPrefs.chosen.keys).compactMap { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            return Entry(id: id, name: name, icon: NSWorkspace.shared.icon(forFile: url.path), on: !TypingPrefs.isOff(in: id))
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
