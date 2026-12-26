import AppKit
import AVFoundation
import Carbon.HIToolbox
import Combine
import PEACore
import SwiftUI

@MainActor
final class DictationStatus: ObservableObject {
    enum Engine: Equatable {
        case checking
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
    /// `HoldKeyMonitor.keyPresses` on the first poll after the press.
    /// Sampling inside the flags-changed callback is too early: that
    /// press can still post its own keyDown.
    private var keyPressesAtPress: UInt32 = 0
    /// Bumped on each press so the next poll stores a fresh keyDown count.
    private var pressSerial = 0
    private var keyPressesBaselineSerial = 0
    private var holdKeyPoll = HoldKeyPoll()
    private var holdPoll: Timer?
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

    /// Loads the speech model when this Mac already has it; it never
    /// starts a download on its own.
    func start() {
        capture.onBuffer = { [transcriber] buffer in transcriber?.feed(buffer) }
        capture.onLevel = { [weak self] level in self?.hud.model.level = level }
        capture.onInterruption = { [weak self] in self?.abort("The microphone went away.") }

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.send(.cancelled, because: "sleep or screen lock") }
            })
        }
        // Leaving System Settings for any app. A nil global monitor is
        // installed again here, without prompting.
        observers.append(workspace.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.retryHoldMonitorIfNeeded() }
        })
        Task { await refreshStatus() }
    }

    func prepareForTermination() {
        stopHoldPoll()
        send(.cancelled, because: "quitting")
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
            holdKeyPoll = HoldKeyPoll()
            keyPressesBaselineSerial = 0
        }
        if holdKey == nil {
            holdKeys.stop()
            stopHoldPoll()
        } else {
            armHoldMonitor()
            startHoldPoll()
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

    /// `reason` is for the log, which has to say why a recording ended.
    /// Never put dictated text in it.
    private func send(_ event: DictationFlow.Event, because reason: String = "") {
        let before = flow.state
        let effect = flow.handle(event)
        if let effect {
            Log.dictation.notice("\(String(describing: effect), privacy: .public): \(String(describing: event), privacy: .public) while \(String(describing: before), privacy: .public). \(reason, privacy: .public)")
        }
        switch effect {
        case .startRecording: startRecording()
        case .finishAndInsert: finishAndInsert()
        case .discard: discard()
        case nil: break
        }
    }

    private func armHoldMonitor() {
        holdKeys.start { [weak self] keyCode, flags in
            self?.handle(
                self?.holdTracker?.modifiersChanged(keyCode: keyCode, flags: flags),
                because: "event: key \(keyCode), flags 0x\(String(flags, radix: 16))"
            )
        }
    }

    /// The global monitor stays nil until it can be installed. Try again
    /// when some app becomes active (the user may have just left System
    /// Settings). No accessibility prompt: that check stays false for an
    /// ad-hoc build and asks again on every paste.
    private func retryHoldMonitorIfNeeded() {
        guard prefs.dictationShortcutsEnabled, prefs.dictationHoldKey != nil else { return }
        guard !holdKeys.isGlobalInstalled else { return }
        armHoldMonitor()
    }

    private func handle(_ signal: HoldKeyTracker.Signal?, because reason: String) {
        switch signal {
        case .pressed:
            holdKeyPoll.pressed()
            pressSerial += 1
            keyPressesBaselineSerial = 0
            // Settings is waiting for a shortcut; ⌥ may be part of it.
            guard !prefs.isCapturingShortcut else { return }
            send(.shortcutPressed(at: Self.now), because: reason)
        case .released:
            holdKeyPoll.released()
            send(.shortcutReleased(at: Self.now), because: reason)
        case .interrupted:
            // ⌥E, not dictation. A recording the menu started, or text
            // that is being finished, is left alone. The key may still
            // be down, so the poll must not treat the next tick as a new press.
            if case .recording(.hold, _) = flow.state { send(.cancelled, because: "interrupted, \(reason)") }
        case nil:
            break
        }
    }

    /// Nothing gets recorded: say why, and go back to idle.
    private func abort(_ message: String) {
        guard flow.state != .idle else { return }
        send(.cancelled, because: message)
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
            AudioCapture.requestPermission { [weak self] in self?.status.microphone = AudioCapture.permission }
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
    /// shortcuts meanwhile. So while a held shortcut recording runs, the
    /// letter itself is watched too. A hold key uses `startHoldPoll` instead.
    private func watchKey() {
        guard holdTracker?.key == nil else { return }
        guard case .recording(.hold, _) = flow.state else { return }
        let character = prefs.dictationShortcut.character
        guard let key = KeyboardLayout.keyCode(for: character) ?? KeyboardLayout.ansiKeyCode(for: character) else { return }
        var sawDown = false
        keyWatch = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            if CGEventSource.keyState(.hidSystemState, key: key) {
                sawDown = true
            } else if sawDown {
                MainActor.assumeIsolated { self?.send(.shortcutReleased(at: Self.now)) }
            }
        }
    }

    /// One poll for as long as a hold key is configured. A down edge
    /// starts; an up edge (150 ms) releases, through the tracker.
    /// `.flagsChanged` is still the immediate path. Runs in `.common` so
    /// an open menu does not pause it.
    private func startHoldPoll() {
        guard holdPoll == nil else { return }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollHoldKey() }
        }
        RunLoop.main.add(timer, forMode: .common)
        holdPoll = timer
    }

    private func stopHoldPoll() {
        holdPoll?.invalidate()
        holdPoll = nil
        holdKeyPoll = HoldKeyPoll()
    }

    private func pollHoldKey() {
        guard let key = holdTracker?.key else { return }
        if case .recording(.hold, _) = flow.state {
            // First tick after this press. The companion keyDown has been
            // counted; a later change is a letter (⌥E).
            if keyPressesBaselineSerial != pressSerial {
                keyPressesAtPress = HoldKeyMonitor.keyPresses
                keyPressesBaselineSerial = pressSerial
            } else if HoldKeyMonitor.keyPresses != keyPressesAtPress {
                handle(
                    holdTracker?.otherKeyPressed(),
                    because: "key presses went from \(keyPressesAtPress) to \(HoldKeyMonitor.keyPresses)"
                )
            }
        }

        let raw = NSEvent.modifierFlags.rawValue
        let keyDown = HoldKey.needsKeyState(raw)
            && CGEventSource.keyState(.combinedSessionState, key: key.keyCode)
        let sample = key.pollSample(raw: raw, keyDown: keyDown)
        let reason = "poll: flags 0x\(String(raw, radix: 16)), key state \(keyDown)"
        switch holdKeyPoll.read(isDown: sample.isDown) {
        case .down:
            // Physical rising edge, even when other modifiers mean it is
            // not dictation. Otherwise releasing those modifiers would
            // look like a new press.
            handle(holdTracker?.modifiersChanged(keyCode: sample.keyCode, flags: sample.flags), because: reason)
        case .up:
            handle(holdTracker?.modifiersChanged(keyCode: key.keyCode, flags: 0), because: reason)
        case nil:
            break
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
                self?.send(.cancelled, because: "Escape")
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
