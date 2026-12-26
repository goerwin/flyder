import AVFoundation
import UIKit

/// Records the microphone into an AAC file.
@MainActor
final class MicrophoneRecorder: VoiceRecorder {
    private var engine: AVAudioEngine?
    private var sink: AudioSink?
    private var observers: [NSObjectProtocol] = []

    var permission: MicrophonePermission {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: .allowed
        case .denied: .off
        default: .notAsked
        }
    }

    func requestPermission() async -> Bool {
        // iOS can only ask while the app is on screen.
        guard permission == .notAsked, UIApplication.shared.applicationState != .background else { return permission == .allowed }
        return await AVAudioApplication.requestRecordPermission()
    }

    func start(writingTo file: URL, onEvent: @escaping @MainActor (RecorderEvent) -> Void) async throws {
        try activateSession()
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let sink = try AudioSink(file: file) { level in Task { @MainActor in onEvent(.level(level)) } }
            let engine = AVAudioEngine()
            self.sink = sink
            self.engine = engine
            try listen()
            observe(engine, onEvent)
        } catch {
            await stop()
            throw error
        }
    }

    func stop() async {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        sink?.close()
        sink = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func activateSession() throws {
        let session = AVAudioSession.sharedInstance()
        do {
            // Pauses music, so it doesn't end up in the recording.
            try session.setCategory(.playAndRecord, options: [.allowBluetoothHFP])
            try session.setActive(true)
        } catch {
            // From the background iOS may not let the app pause others.
            try session.setCategory(.playAndRecord, options: [.allowBluetoothHFP, .mixWithOthers])
            try session.setActive(true)
        }
    }

    private func listen() throws {
        guard let engine, let sink else { return }
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
        try input.installTap(onBus: 0, bufferSize: 4096, format: format, block: sink.tap(from: format))
        engine.prepare()
        try engine.start()
    }

    private func observe(_ engine: AVAudioEngine, _ onEvent: @escaping @MainActor (RecorderEvent) -> Void) {
        let center = NotificationCenter.default
        observers = [
            // Headphones connected or taken off: the engine stops, and the microphone may be another.
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    do { try self?.listen() } catch { onEvent(.interrupted) }
                }
            },
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
                let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                guard type == AVAudioSession.InterruptionType.began.rawValue else { return }
                MainActor.assumeIsolated { onEvent(.interrupted) }
            },
            center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { onEvent(.interrupted) }
            },
        ]
    }
}

/// Takes the microphone's buffers on the audio thread: into the file, and the level.
final class AudioSink: @unchecked Sendable {
    /// Plenty for speech.
    static let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!

    private let lock = NSLock()
    private var file: AVAudioFile?
    private let onLevel: @Sendable (Float) -> Void

    init(file: URL, onLevel: @escaping @Sendable (Float) -> Void) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Self.format.sampleRate,
            AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32_000,
        ]
        self.file = try AVAudioFile(forWriting: file, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
        self.onLevel = onLevel
    }

    func tap(from source: AVAudioFormat) throws -> AVAudioNodeTapBlock {
        guard let converter = AVAudioConverter(from: source, to: Self.format) else { throw CocoaError(.featureUnsupported) }
        return { [self] buffer, _ in
            guard let converted = Self.convert(buffer, with: converter), converted.frameLength > 0 else { return }
            lock.withLock { try? file?.write(from: converted) }
            onLevel(Self.level(of: converted))
        }
    }

    func close() {
        lock.withLock {
            file?.close()
            file = nil
        }
    }

    private static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter) -> AVAudioPCMBuffer? {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 32
        guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        nonisolated(unsafe) var isFed = false
        nonisolated(unsafe) let buffer = buffer
        converter.convert(to: converted, error: nil) { _, status in
            status.pointee = isFed ? .noDataNow : .haveData
            defer { isFed = true }
            return isFed ? nil : buffer
        }
        return converted
    }

    /// 0 for silence (-50 dB), 1 for as loud as it gets.
    private static func level(of buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.int16ChannelData?[0] else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) {
            let sample = Float(samples[index]) / Float(Int16.max)
            sum += sample * sample
        }
        let decibels = 10 * log10(max(sum / Float(buffer.frameLength), 1e-9))
        return min(max((decibels + 50) / 50, 0), 1)
    }
}
