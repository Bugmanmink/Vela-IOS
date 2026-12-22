import Foundation
import Observation

/// The lyrics on screen. Songs are only looked up while the lyrics are open.
@MainActor
@Observable
final class LyricsController {
    enum State: Equatable {
        case loading
        case loaded(FoundLyrics)
        case unavailable
        case failed(String)
    }

    private(set) var state: State = .loading
    private var trackID: UUID?
    private let service: LyricsService

    init(service: LyricsService) {
        self.service = service
    }

    /// Call from a task that is cancelled when the song changes.
    func load(_ track: Track) async {
        if trackID == track.id, case .loaded = state { return }
        trackID = track.id
        state = .loading
        do {
            // Skipping through several songs quickly shouldn't send a request for each one.
            try await Task.sleep(for: .milliseconds(250))
            let lyrics = try await service.lyrics(for: track)
            guard !Task.isCancelled, trackID == track.id else { return }
            state = lyrics.map(State.loaded) ?? .unavailable
        } catch {
            guard !Task.isCancelled, trackID == track.id else { return }
            state = .failed(error.localizedDescription)
        }
    }
}
