import AVFoundation
import Observation

/// Plays one recording at a time.
@MainActor
@Observable
final class RecordingPlayer: NSObject, AVAudioPlayerDelegate {
    private(set) var playing: UUID?
    private var player: AVAudioPlayer?
    /// How far the one playing is, 0...1. Not observable: read it on every frame.
    var progress: Double {
        guard let player, player.duration > 0 else { return 0 }
        return player.currentTime / player.duration
    }

    func toggle(_ id: UUID, at audio: URL) {
        guard playing != id else { return stop() }
        stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        guard let player = try? AVAudioPlayer(contentsOf: audio) else { return }
        player.delegate = self
        guard player.play() else { return }
        self.player = player
        playing = id
    }

    func stop() {
        guard player != nil else { return }
        player?.stop()
        player = nil
        playing = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.stop() }
    }
}
