import AVFoundation

/// Recordings in a folder of the app's own storage: a JSON list and one audio file each.
struct RecordingFiles: RecordingStore {
    let root: URL
    private var list: URL { root.appending(path: "recordings.json") }

    func load() -> [VoiceRecording] {
        (try? Data(contentsOf: list)).flatMap { try? JSONDecoder().decode([VoiceRecording].self, from: $0) } ?? []
    }

    func save(_ recordings: [VoiceRecording]) {
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try JSONEncoder().encode(recordings).write(to: list, options: .atomic)
        } catch {
            NSLog("Flyder: could not save the list of recordings: \(error)")
        }
    }

    /// Plain AAC (ADTS): every frame stands alone, so a recording cut short by a killed app
    /// still opens. M4A and CAF need an index that is only written at the end.
    func audio(of id: UUID) -> URL { root.appending(path: "\(id).aac") }

    func duration(of id: UUID) -> TimeInterval {
        guard let file = try? AVAudioFile(forReading: audio(of: id)) else { return 0 }
        return Double(file.length) / file.processingFormat.sampleRate
    }

    func deleteAudio(of id: UUID) { try? FileManager.default.removeItem(at: audio(of: id)) }
}
