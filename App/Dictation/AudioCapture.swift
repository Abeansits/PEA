import AppKit
import AVFoundation

/// The microphone, converted to the format the speech engine wants.
///
/// `onBuffer` runs on the audio thread, so it must not touch anything on
/// the main actor. `onLevel` and `onInterruption` run on the main queue.
final class AudioCapture {
    var onBuffer: ((AVAudioPCMBuffer) -> Void)?
    /// How loud the last buffer was, 0…1.
    var onLevel: ((Float) -> Void)?
    /// The microphone went away and recording couldn't carry on.
    var onInterruption: (() -> Void)?

    private let engine = AVAudioEngine()
    private var observer: NSObjectProtocol?
    private(set) var isRunning = false
    /// One queued route-change restart. A second notice while it waits is dropped.
    private var routeRestartQueued = false
    /// Bumped on every `start`, so a restart queued for the previous take is ignored.
    private var captureID = 0

    static var permission: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    static func requestPermission(_ done: @escaping @MainActor () -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { _ in
            Task { @MainActor in done() }
        }
    }

    static func openMicrophoneSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    func start(format: AVAudioFormat) throws {
        stop()
        captureID += 1
        let captureID = self.captureID
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        // No input device reports a rate of 0.
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0,
              let converter = AVAudioConverter(from: inputFormat, to: format)
        else { throw DictationError.noMicrophone }

        let ratio = format.sampleRate / inputFormat.sampleRate
        input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            guard let self else { return }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
            guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
            // One buffer in per call. The converter keeps what it needs
            // between calls, so the resampling has no seams.
            var handedOver = false
            var error: NSError?
            converter.convert(to: converted, error: &error) { _, status in
                if handedOver {
                    status.pointee = .noDataNow
                    return nil
                }
                handedOver = true
                status.pointee = .haveData
                return buffer
            }
            guard error == nil, converted.frameLength > 0 else { return }
            self.onBuffer?(converted)
            let level = Self.level(of: buffer)
            DispatchQueue.main.async { self.onLevel?(level) }
        }

        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            // AirPods switch to their microphone mode when recording
            // starts, and that stops the engine. Restart off this
            // callback: doing it here re-enters start and can abort the take.
            guard let self, self.isRunning, self.captureID == captureID, !self.routeRestartQueued else { return }
            self.routeRestartQueued = true
            Log.dictation.notice("The audio input changed while recording")
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.routeRestartQueued = false
                guard self.isRunning, self.captureID == captureID, !self.engine.isRunning else { return }
                do {
                    try self.start(format: format)
                } catch {
                    Log.dictation.error("Could not restart the microphone: \(error.localizedDescription, privacy: .public)")
                    self.stop()
                    self.onInterruption?()
                }
            }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            stop()
            throw error
        }
        isRunning = true
    }

    func stop() {
        routeRestartQueued = false
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine.inputNode.removeTap(onBus: 0)
        if engine.isRunning { engine.stop() }
        isRunning = false
    }

    /// Loudness on a scale that looks right in a meter: -50 dB and below
    /// is 0, -10 dB and above is 1.
    private static func level(of buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) {
            sum += samples[index] * samples[index]
        }
        let rms = (sum / Float(buffer.frameLength)).squareRoot()
        let decibels = 20 * log10(max(rms, 0.000_01))
        return min(max((decibels + 50) / 40, 0), 1)
    }
}
