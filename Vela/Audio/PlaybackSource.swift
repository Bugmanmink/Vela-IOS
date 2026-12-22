import Foundation

enum PlaybackError: LocalizedError, Equatable {
    case noAudio(title: String)
    case fileMissing(title: String)
    case playbackFailed(title: String, reason: String)

    var errorDescription: String? {
        switch self {
        case .noAudio(let title):
            "“\(title)” has no audio yet. Import the file, or play it from your own server."
        case .fileMissing(let title):
            "The audio file for “\(title)” is missing. Import it again to relink it."
        case .playbackFailed(let title, let reason):
            "“\(title)” couldn't be played. \(reason)"
        }
    }
}

/// Finds something to play for a track. The audio engine only knows about this protocol, so your
/// own server can be added next to local files without changing the player.
protocol PlaybackSource: Sendable {
    func playableURL(for track: Track) async throws -> URL
}

/// Plays files stored on this iPhone.
struct LocalFileSource: PlaybackSource {
    let locations: LibraryLocations

    func playableURL(for track: Track) async throws -> URL {
        guard let file = track.localFile else {
            throw PlaybackError.noAudio(title: track.title)
        }
        let url = locations.audioFile(named: file.fileName)
        guard FileManager.default.fileExists(at: url) else {
            throw PlaybackError.fileMissing(title: track.title)
        }
        return url
    }
}
