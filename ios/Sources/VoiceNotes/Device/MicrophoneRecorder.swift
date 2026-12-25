import AVFoundation
import Speech
import UIKit

/// Records the microphone into an AAC file, and shows what it hears meanwhile.
@MainActor
final class MicrophoneRecorder: VoiceRecorder {
    private var engine: AVAudioEngine?
    private var sink: AudioSink?
    private var live: LiveTranscription?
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
            let live = await LiveTranscription { text in Task { @MainActor in onEvent(.heard(text)) } }
            let sink = try AudioSink(file: file, live: live) { level in Task { @MainActor in onEvent(.level(level)) } }
            let engine = AVAudioEngine()
            self.live = live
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
        await live?.stop()
        live = nil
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

/// Takes the microphone's buffers on the audio thread: into the file, the live transcription
/// and the level.
final class AudioSink: @unchecked Sendable {
    /// Plenty for speech, and what Apple's transcriber takes.
    static let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!

    private let lock = NSLock()
    private var file: AVAudioFile?
    private let live: LiveTranscription
    private let onLevel: @Sendable (Float) -> Void

    init(file: URL, live: LiveTranscription, onLevel: @escaping @Sendable (Float) -> Void) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Self.format.sampleRate,
            AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32_000,
        ]
        self.file = try AVAudioFile(forWriting: file, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
        self.live = live
        self.onLevel = onLevel
    }

    func tap(from source: AVAudioFormat) throws -> AVAudioNodeTapBlock {
        guard let converter = AVAudioConverter(from: source, to: Self.format) else { throw CocoaError(.featureUnsupported) }
        return { [self] buffer, _ in
            guard let converted = Self.convert(buffer, with: converter), converted.frameLength > 0 else { return }
            lock.withLock { try? file?.write(from: converted) }
            onLevel(Self.level(of: converted))
            live.hear(converted)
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

/// Shows words while recording. Only a preview: if it can't run, the recording goes on.
final class LiveTranscription: Sendable {
    private let analyzer: SpeechAnalyzer?
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let tasks: [Task<Void, Never>]

    init(onText: @escaping @Sendable (String) -> Void) async {
        let (stream, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        self.input = input
        var modules: [(SpeechLanguage, SpeechTranscriber)] = []
        for language in SpeechLanguage.allCases where await AppleTranscriber().modelState(.language(language)) == .ready {
            modules.append((language, AppleTranscriber.module(language, live: true)))
        }
        guard !modules.isEmpty, await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules.map(\.1)) == AudioSink.format else {
            analyzer = nil
            tasks = []
            input.finish()
            return
        }
        let analyzer = SpeechAnalyzer(modules: modules.map(\.1))
        self.analyzer = analyzer
        let heard = HeardByLanguage()
        tasks = modules.map { language, module in
            Task {
                do {
                    for try await result in module.results { onText(await heard.add(result.text, isFinal: result.isFinal, in: language)) }
                } catch {
                    NSLog("Flyder: live transcription stopped: \(error)")
                }
            }
        } + [Task { try? await analyzer.start(inputSequence: stream) }]
    }

    func hear(_ buffer: AVAudioPCMBuffer) { input.yield(AnalyzerInput(buffer: buffer)) }

    func stop() async {
        input.finish()
        await analyzer?.cancelAndFinishNow()
        tasks.forEach { $0.cancel() }
    }
}

/// Picks which language's text to show while both listen.
private actor HeardByLanguage {
    private var heard: [SpeechLanguage: HeardText] = [:]

    func add(_ text: AttributedString, isFinal: Bool, in language: SpeechLanguage) -> String {
        heard[language, default: HeardText()].add(text, isFinal: isFinal)
        let transcripts = SpeechLanguage.allCases.compactMap { language in
            heard[language].map { Transcript(text: $0.text, confidence: $0.confidence) }
        }
        return Transcript.best(of: transcripts)?.text ?? ""
    }
}
