import AVFoundation
import Speech

/// Whether a speech engine can run right now.
enum TranscriberStatus: Equatable {
    case ready
    /// The speech model isn't on this Mac yet.
    case needsDownload
    case downloading
    /// No model for this language.
    case unsupported
}

/// A speech engine. Dictation only talks to this, so another engine
/// (Parakeet, say) can replace Apple's without touching the rest.
///
/// One recording is `begin`, any number of `feed`s, then `finish` or
/// `cancel`. `feed` is called from the audio thread.
@MainActor
protocol Transcriber: AnyObject {
    func status() async -> TranscriberStatus
    /// Downloads the speech model. `progress` gets 0…1.
    func install(progress: @escaping @MainActor (Double) -> Void) async throws
    /// Loads the model and returns the audio format `feed` expects. Cheap
    /// after the first call.
    func prepare() async throws -> AVAudioFormat
    /// Starts a recording. `onResult` gets each piece of text; a piece
    /// that isn't final replaces the last one that wasn't.
    func begin(onResult: @escaping @MainActor (_ text: String, _ isFinal: Bool) -> Void)
    nonisolated func feed(_ buffer: AVAudioPCMBuffer)
    /// Ends the audio and returns once every result has been delivered.
    func finish() async throws
    /// Drops the recording. A new one may begin straight away.
    func cancel()
}

/// Apple's on-device recognizer (`SpeechAnalyzer` with `SpeechTranscriber`).
/// It needs no speech-recognition permission, only the microphone the
/// audio comes from.
@available(macOS 26, *)
@MainActor
final class AppleTranscriber: Transcriber {
    private var locale: Locale?
    private var format: AVAudioFormat?
    private var current: Recording?
    private let pipe = AudioPipe()

    /// The Mac's language when there's a model for it, otherwise US English.
    private func resolvedLocale() async -> Locale {
        if let locale { return locale }
        let found = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current) ?? Locale(identifier: "en_US")
        locale = found
        return found
    }

    /// A module belongs to one analyzer, so each recording gets a new one.
    private func makeModule() async -> SpeechTranscriber {
        SpeechTranscriber(locale: await resolvedLocale(), preset: .progressiveTranscription)
    }

    func status() async -> TranscriberStatus {
        let module = await makeModule()
        // A model macOS already has still reads as "supported" until this
        // app asks for it. Asking is instant then, and downloads nothing.
        if await AssetInventory.status(forModules: [module]) == .supported,
           await SpeechTranscriber.installedLocales.contains(await resolvedLocale()),
           let request = try? await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try? await request.downloadAndInstall()
        }
        switch await AssetInventory.status(forModules: [module]) {
        case .installed: return .ready
        case .supported: return .needsDownload
        case .downloading: return .downloading
        case .unsupported: return .unsupported
        @unknown default: return .unsupported
        }
    }

    func install(progress: @escaping @MainActor (Double) -> Void) async throws {
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [await makeModule()]) else { return }
        let observation = request.progress.observe(\.fractionCompleted) { value, _ in
            let fraction = value.fractionCompleted
            Task { @MainActor in progress(fraction) }
        }
        defer { observation.invalidate() }
        try await request.downloadAndInstall()
    }

    func prepare() async throws -> AVAudioFormat {
        if let format { return format }
        let module = await makeModule()
        guard let best = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw DictationError.noAudioFormat
        }
        // Loads the model now, so the first recording doesn't wait for it.
        try await SpeechAnalyzer(modules: [module]).prepareToAnalyze(in: best)
        format = best
        return best
    }

    func begin(onResult: @escaping @MainActor (String, Bool) -> Void) {
        cancel()
        // Open before the analyzer is: audio that arrives meanwhile waits
        // in the stream instead of being lost.
        let audio = pipe.open()
        let recording = Recording()
        current = recording
        recording.startup = Task {
            let module = await makeModule()
            let analyzer = SpeechAnalyzer(modules: [module])
            recording.analyzer = analyzer
            recording.results = Task {
                do {
                    for try await result in module.results {
                        onResult(String(result.text.characters), result.isFinal)
                    }
                } catch {
                    Log.dictation.error("Speech results ended early: \(error.localizedDescription, privacy: .public)")
                }
            }
            try await analyzer.start(inputSequence: audio)
        }
    }

    nonisolated func feed(_ buffer: AVAudioPCMBuffer) {
        pipe.send(buffer)
    }

    func finish() async throws {
        // With no audio at all, the analyzer never finishes.
        guard pipe.hasAudio else { return cancel() }
        guard let recording = current else { return }
        current = nil
        pipe.close()
        try await recording.startup?.value
        try await recording.analyzer?.finalizeAndFinishThroughEndOfInput()
        await recording.results?.value
    }

    /// Not async on purpose: the recording is let go before this returns,
    /// so a new one can begin right away and the old one's teardown, which
    /// takes a moment, can't reach it.
    func cancel() {
        guard let recording = current else { return }
        current = nil
        pipe.close()
        recording.results?.cancel()
        Task {
            _ = try? await recording.startup?.value
            await recording.analyzer?.cancelAndFinishNow()
        }
    }

    /// One press of the shortcut.
    private final class Recording {
        var analyzer: SpeechAnalyzer?
        var startup: Task<Void, Error>?
        var results: Task<Void, Never>?
    }
}

/// Carries audio from the audio thread to the analyzer.
@available(macOS 26, *)
private final class AudioPipe: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var sent = 0

    /// True once the open stream has been given a buffer.
    var hasAudio: Bool { lock.withLock { sent > 0 } }

    func open() -> AsyncStream<AnalyzerInput> {
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        lock.withLock {
            self.continuation?.finish()
            self.continuation = continuation
            sent = 0
        }
        return stream
    }

    func send(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            guard let continuation else { return }
            continuation.yield(AnalyzerInput(buffer: buffer))
            sent += 1
        }
    }

    func close() {
        lock.withLock {
            continuation?.finish()
            continuation = nil
        }
    }
}

enum DictationError: Error {
    case noAudioFormat
    case noMicrophone
}
