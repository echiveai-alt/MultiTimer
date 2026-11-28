import AVFoundation
import Foundation
import TimerCore

@MainActor
final class SoundPlayer {
    private var transitionPlayer: AVAudioPlayer?
    private var finalPlayer: AVAudioPlayer?
    private(set) var initializationError: String?

    init() {
        do {
            transitionPlayer = try Self.makePlayer(name: "transition", volume: 0.7)
            finalPlayer = try Self.makePlayer(name: "finish", volume: 0.9)
        } catch {
            initializationError = "Sounds could not be loaded: \(error.localizedDescription)"
        }
    }

    func play(_ alert: TimerAlert) -> Bool {
        stop()
        let player = alert == .final ? finalPlayer : transitionPlayer
        player?.currentTime = 0
        return player?.play() ?? false
    }

    func stop() {
        transitionPlayer?.stop()
        finalPlayer?.stop()
    }

    private static func makePlayer(name: String, volume: Float) throws -> AVAudioPlayer {
        // The packaged app keeps assets in Contents/Resources; swift run uses its resource bundle.
        let url = Bundle.main.url(forResource: name, withExtension: "wav")
            ?? Bundle.module.url(forResource: name, withExtension: "wav")
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        let player = try AVAudioPlayer(contentsOf: url)
        player.volume = volume
        player.prepareToPlay()
        return player
    }
}
