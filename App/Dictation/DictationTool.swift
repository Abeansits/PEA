import AppKit
import AVFoundation
import Carbon.HIToolbox
import Combine
import PEACore
import SwiftUI

/// What Settings shows about the speech model.
@MainActor
final class DictationStatus: ObservableObject {
    enum Engine: Equatable {
        case checking
        /// The Mac is older than macOS 26.
        case needsNewerSystem
        case unsupported
        case needsDownload
        case downloading(Double)
        case ready
    }

    @Published var engine: Engine = .checking
    @Published var microphone = AudioCapture.permission
}

/// Hold a shortcut, speak, let go: the text is typed where the cursor is.
/// Speech is turned into text on this Mac; no audio or text leaves it.
@MainActor
final class DictationTool: NSObject, PEATool {
    let id = "dictation"
    let title = "Dictation"
    let settingsSymbol = "mic"
    let statusMenuTitle: String? = "Dictation"

    let status = DictationStatus()

    private let prefs: Preferences
    private weak var clipboard: ClipboardAccess?
    private let inserter: SelectionReader
    private let transcriber: Transcriber?
    private let capture = AudioCapture()
    private let cleanup = LanguageCleanup()
    private let hud = DictationHUD()

    private var flow = DictationFlow()
    private var transcript = TranscriptAssembler()
    private var format: AVAudioFormat?
    /// Goes up with every recording and every cancel. Work that finishes
    /// for an older number is dropped.
    private var generation = 0
    /// The app that was in front when recording started.
    private var target: pid_t?
    private var lastTranscript: String?

    private weak var hotKeys: HotKeyCenter?
    private var escapeTokens: [UInt32] = []
    private var keyWatch: Timer?
    private let holdKeys = HoldKeyMonitor()
    private var holdTracker: HoldKeyTracker?
    /// `HoldKeyMonitor.keyPresses` when the hold key went down.
    private var keyPressesAtPress: UInt32 = 0
    private var limitTimer: Timer?
    private var observers: [NSObjectProtocol] = []

    /// A little more audio after the key comes up: people let go on the
    /// last word, not after it.
    private static let tail: Duration = .milliseconds(200)
    /// Finishing takes about 0.15 s. Past this, something is stuck.
    private static let finishLimit: Duration = .seconds(5)

    init(prefs: Preferences, clipboard: ClipboardAccess) {
        self.prefs = prefs
        self.clipboard = clipboard
        self.inserter = SelectionReader(clipboard: clipboard)
        if #available(macOS 26, *) {
            transcriber = AppleTranscriber()
        } else {
            transcriber = nil
        }
        super.init()
    }

    /// Called by the host after launch. Loads the speech model when this
    /// Mac already has it; it never starts a download on its own.
    func start() {
        capture.onBuffer = { [transcriber] buffer in transcriber?.feed(buffer) }
        capture.onLevel = { [weak self] level in self?.hud.model.level = level }
        capture.onInterruption = { [weak self] in self?.abort("The microphone went away.") }

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.send(.cancelled) }
            })
        }
        Task { await refreshStatus() }
    }

    /// Called by the host on quit.
    func prepareForTermination() {
        send(.cancelled)
    }

    func settingsView() -> AnyView {
        AnyView(DictationSettingsView(
            prefs: prefs, status: status,
            refresh: { [weak self] in Task { await self?.refreshStatus() } },
            download: { [weak self] in Task { await self?.downloadModel() } }
        ))
    }

    func installHotKeys(into center: HotKeyCenter) {
        hotKeys = center
        // The host just unregistered everything, Escape included.
        escapeTokens = []
        if flow.state != .idle { holdEscape() }
        let holdKey = prefs.dictationShortcutsEnabled ? prefs.dictationHoldKey : nil
        // Kept across re-installs: the key may be held right now.
        if holdTracker?.key != holdKey {
            holdTracker = holdKey.map(HoldKeyTracker.init)
        }
        if holdKey == nil {
            holdKeys.stop()
        } else {
            holdKeys.start { [weak self] keyCode, flags in
                self?.handle(self?.holdTracker?.modifiersChanged(keyCode: keyCode, flags: flags))
            }
        }
        guard prefs.dictationShortcutsEnabled, holdKey == nil else { return }
        let shortcut = prefs.dictationShortcut
        center.register(
            shortcut.character, modifiers: shortcut.carbonModifiers,
            onPress: { [weak self] in self?.send(.shortcutPressed(at: Self.now)) },
            onRelease: { [weak self] in self?.send(.shortcutReleased(at: Self.now)) }
        )
    }

    func menuItems() -> [NSMenuItem] {
        let shortcut = prefs.dictationShortcut
        let toggle = NSMenuItem(
            title: flow.state == .idle ? "Start Dictation" : "Stop Dictation",
            action: #selector(toggleFromMenu),
            keyEquivalent: prefs.dictationShortcutsEnabled && prefs.dictationHoldKey == nil ? shortcut.key : ""
        )
        toggle.keyEquivalentModifierMask = shortcut.modifierFlags
        toggle.target = self
        let again = NSMenuItem(title: "Paste Last Dictation", action: #selector(pasteLastFromMenu), keyEquivalent: "")
        again.target = lastTranscript == nil ? nil : self
        again.isEnabled = lastTranscript != nil
        return [toggle, again]
    }

    // MARK: Events

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func send(_ event: DictationFlow.Event) {
        switch flow.handle(event) {
        case .startRecording: startRecording()
        case .finishAndInsert: finishAndInsert()
        case .discard: discard()
        case nil: break
        }
    }

    private func handle(_ signal: HoldKeyTracker.Signal?) {
        switch signal {
        case .pressed:
            // Settings is waiting for a shortcut; ⌥ may be part of it.
            guard !prefs.isCapturingShortcut else { return }
            keyPressesAtPress = HoldKeyMonitor.keyPresses
            send(.shortcutPressed(at: Self.now))
        case .released:
            send(.shortcutReleased(at: Self.now))
        case .interrupted:
            // ⌥E, not dictation. A recording the menu started, or text
            // that is being finished, is left alone.
            if case .recording(.hold, _) = flow.state { send(.cancelled) }
        case nil:
            break
        }
    }

    /// Nothing gets recorded: say why, and go back to idle.
    private func abort(_ message: String) {
        guard flow.state != .idle else { return }
        send(.cancelled)
        hud.flash(message)
    }

    // MARK: Recording

    private func startRecording() {
        guard let transcriber else {
            return abort("Dictation needs macOS 26 or later.")
        }
        switch AudioCapture.permission {
        case .authorized:
            break
        case .notDetermined:
            AudioCapture.requestPermission { [weak self] _ in self?.status.microphone = AudioCapture.permission }
            return abort("Allow the microphone, then try again.")
        default:
            return abort("The microphone is off for PEA. See Settings → Dictation.")
        }
        // Without this the text could only reach the clipboard.
        guard Paster.canPostEvents else {
            Paster.requestAccess()
            return abort("Allow PEA to paste, then try again.")
        }
        guard let format else {
            Task { await refreshStatus() }
            return abort(status.engine == .needsDownload
                ? "The speech model isn't downloaded. See Settings → Dictation."
                : "Getting the speech model ready. Try again in a moment.")
        }

        generation += 1
        let recording = generation
        target = NSWorkspace.shared.frontmostApplication?.processIdentifier
        transcript = TranscriptAssembler()
        transcriber.begin { [weak self] text, isFinal in
            guard let self, self.generation == recording else { return }
            self.transcript.add(text, isFinal: isFinal)
            self.hud.model.text = self.transcript.text
        }
        do {
            try capture.start(format: format)
        } catch {
            Log.dictation.error("Could not start the microphone: \(error.localizedDescription, privacy: .public)")
            return abort("No microphone found.")
        }
        hud.showListening()
        holdEscape()
        watchKey()
        limitTimer = Timer.scheduledTimer(withTimeInterval: DictationFlow.maximumDuration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.send(.timedOut) }
        }
        if prefs.dictationModelCleanup { cleanup.prewarm() }
    }

    private func finishAndInsert() {
        stopTimers()
        hud.showWorking()
        let recording = generation
        let released = ContinuousClock.now
        Task {
            try? await Task.sleep(for: Self.tail)
            // Cancelled during the tail; a new recording may have begun.
            guard generation == recording else { return }
            capture.stop()
            // What was heard so far is still used if finishing stalls.
            let finished: Bool? = await withDeadline(Self.finishLimit) { [transcriber] in
                do {
                    try await transcriber?.finish()
                } catch {
                    Log.dictation.error("Transcription failed: \(error.localizedDescription, privacy: .public)")
                }
                return true
            }
            if finished == nil {
                Log.dictation.error("Transcription didn't finish in time")
            }
            // Cancelled while the last words were being finished.
            guard generation == recording else { return }

            let cleaner = TranscriptCleaner(removesFillers: prefs.dictationRemovesFillers, vocabulary: prefs.dictationVocabulary)
            var text = cleaner.clean(transcript.text)
            if !text.isEmpty, prefs.dictationModelCleanup,
               let suggestion = await cleanup.clean(text), CleanupGuard.accepts(original: text, cleaned: suggestion) {
                text = suggestion
            }
            guard generation == recording else { return }

            releaseEscape()
            Log.dictation.info("Released to text in \((ContinuousClock.now - released).formatted(), privacy: .public)")
            if text.isEmpty {
                hud.flash("Didn't catch that.", for: .seconds(1.5))
            } else {
                lastTranscript = text
                await insert(text)
            }
            send(.finished)
        }
    }

    /// Escape, a quick tap, sleep, or something went wrong.
    private func discard() {
        generation += 1
        stopTimers()
        releaseEscape()
        capture.stop()
        hud.hide()
        transcriber?.cancel()
    }

    /// Pastes into the app that was in front when recording started. If
    /// another app is in front by now, pasting would put the text in the
    /// wrong place, so it goes on the paste stack instead.
    private func insert(_ text: String) async {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target else {
            let stacked = clipboard?.addToStack(text) == true
            hud.flash(stacked
                ? "You switched apps. The text is on the paste stack: \(prefs.pasteShortcut.symbols)"
                : "You switched apps. Use Dictation → Paste Last Dictation.")
            return
        }
        hud.hide()
        await inserter.replaceSelection(with: prefs.dictationAddsSpace ? text + " " : text)
    }

    // MARK: Keys

    /// Carbon reports the shortcut's key coming up, but not reliably when
    /// ⌃ or ⌥ is let go first, and not at all if Settings rebinds the
    /// shortcuts meanwhile. So while a held recording runs, the key itself
    /// is watched too. Reading its state needs no permission.
    ///
    /// A hold key is watched the same way, and so is every other key: a
    /// letter typed while it is held makes it a shortcut (⌥E), and the
    /// recording is thrown away.
    private func watchKey() {
        guard case .recording(.hold, _) = flow.state else { return }
        let holdKey = holdTracker?.key
        let character = prefs.dictationShortcut.character
        guard let key = holdKey?.keyCode ?? KeyboardLayout.keyCode(for: character) ?? KeyboardLayout.ansiKeyCode(for: character) else { return }
        var sawDown = false
        keyWatch = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            if holdKey != nil {
                MainActor.assumeIsolated {
                    guard let self, HoldKeyMonitor.keyPresses != self.keyPressesAtPress else { return }
                    self.handle(self.holdTracker?.otherKeyPressed())
                }
            }
            if CGEventSource.keyState(.hidSystemState, key: key) {
                sawDown = true
            } else if sawDown {
                MainActor.assumeIsolated { self?.send(.shortcutReleased(at: Self.now)) }
            }
        }
    }

    private func stopTimers() {
        keyWatch?.invalidate()
        keyWatch = nil
        limitTimer?.invalidate()
        limitTimer = nil
    }

    /// Escape cancels, and only belongs to PEA while dictation runs. A
    /// hot key matches its modifiers exactly, and ⌃⌥ (or the hold key)
    /// are still down while recording, so Escape is taken with and
    /// without them.
    private func holdEscape() {
        guard escapeTokens.isEmpty, let hotKeys else { return }
        let held = holdTracker?.key.carbonModifiers ?? prefs.dictationShortcut.carbonModifiers
        for modifiers in Set([0, held]) {
            let token = hotKeys.registerTemporary(.code(kVK_Escape), modifiers: modifiers) { [weak self] in
                self?.send(.cancelled)
            }
            if let token { escapeTokens.append(token) }
        }
    }

    private func releaseEscape() {
        escapeTokens.forEach { hotKeys?.unregister($0) }
        escapeTokens = []
    }

    // MARK: Speech model

    private func refreshStatus() async {
        status.microphone = AudioCapture.permission
        guard let transcriber else {
            status.engine = .needsNewerSystem
            return
        }
        if case .downloading = status.engine { return }
        switch await transcriber.status() {
        case .ready:
            do {
                format = try await transcriber.prepare()
                status.engine = .ready
            } catch {
                Log.dictation.error("Could not load the speech model: \(error.localizedDescription, privacy: .public)")
                status.engine = .unsupported
            }
        case .needsDownload: status.engine = .needsDownload
        case .downloading: status.engine = .downloading(0)
        case .unsupported: status.engine = .unsupported
        }
    }

    private func downloadModel() async {
        guard let transcriber, status.engine == .needsDownload else { return }
        status.engine = .downloading(0)
        do {
            try await transcriber.install { [weak self] fraction in
                self?.status.engine = .downloading(fraction)
            }
        } catch {
            Log.dictation.error("Speech model download failed: \(error.localizedDescription, privacy: .public)")
        }
        status.engine = .checking
        await refreshStatus()
    }

    // MARK: Menu

    @objc private func toggleFromMenu() {
        // Let the menu close and focus return to the previous app first.
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            send(.menuToggled(at: Self.now))
        }
    }

    @objc private func pasteLastFromMenu() {
        guard let lastTranscript else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            await inserter.replaceSelection(with: lastTranscript)
        }
    }
}
