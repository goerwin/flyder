import AVFoundation
import XCTest
@testable import FlyderMobile

final class RecordingFilesTests: XCTestCase {
    private let files = RecordingFiles(root: FileManager.default.temporaryDirectory.appending(path: "recordings-\(UUID())"))

    override func tearDown() {
        try? FileManager.default.removeItem(at: files.root)
    }

    func testTheListComesBack() {
        let recording = VoiceRecording(id: UUID(), date: Date(timeIntervalSince1970: 1), duration: 2, text: "Hola", status: .saved(note: URL(filePath: "/a.md"), entry: "x"))
        files.save([recording])
        XCTAssertEqual(files.load(), [recording])
    }

    /// What's left when the app is killed while recording: a file nobody closed.
    func testAnUnfinishedRecordingStillOpens() async throws {
        files.save([])
        let id = UUID()
        let live = await LiveTranscription { _ in }
        let sink = try AudioSink(file: files.audio(of: id), live: live) { _ in }
        // Like the iPhone's microphone: 48 kHz.
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let tap = try sink.tap(from: format)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_800))
        buffer.frameLength = 4_800
        for _ in 0..<50 { tap(buffer, AVAudioTime()) }
        XCTAssertEqual(files.duration(of: id), 5, accuracy: 0.3)
        withExtendedLifetime(sink) {}
    }
}
