import Foundation
import MediaPlayer
import UIKit

/// Keeps the Lock Screen and Control Center in step with the player.
@MainActor
final class NowPlayingCenter {
    private let artworkStore: ArtworkStore
    private var artworkTask: Task<Void, Never>?
    private var artworkTrackID: UUID?
    private var artwork: MPMediaItemArtwork?

    init(artworkStore: ArtworkStore) {
        self.artworkStore = artworkStore
    }

    func update(track: Track, elapsed: TimeInterval, duration: TimeInterval, isPlaying: Bool) {
        if artworkTrackID != track.id { loadArtwork(for: track) }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            // iOS moves the Lock Screen progress bar itself, using this rate.
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let albumTitle = track.albumTitle {
            info[MPMediaItemPropertyAlbumTitle] = albumTitle
        }
        if let artwork {
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func clear() {
        artworkTask?.cancel()
        artworkTrackID = nil
        artwork = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func loadArtwork(for track: Track) {
        artworkTask?.cancel()
        artworkTrackID = track.id
        artwork = nil
        guard let reference = track.artwork else { return }

        artworkTask = Task {
            guard let image = await artworkStore.image(for: reference, maximumPixelSize: 900),
                  !Task.isCancelled
            else { return }
            let loaded = Self.makeArtwork(from: image)
            artwork = loaded
            // Only the artwork is added here, so newer timing details aren't overwritten.
            MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork] = loaded
        }
    }

    /// iOS calls this closure on a background queue. It has to be created outside the main actor,
    /// or Swift 6 stops the app with an isolation failure when that happens.
    private nonisolated static func makeArtwork(from image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
