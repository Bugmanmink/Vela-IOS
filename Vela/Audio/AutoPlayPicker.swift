import Foundation

/// Chooses what AutoPlay adds when a queue runs out.
enum AutoPlayPicker {
    static let batchSize = 10

    /// Picks at random, leaning towards the same artist and favorites. Songs played recently in
    /// this queue are left out unless there is nothing else.
    static func pick(
        from tracks: [Track],
        after current: Track?,
        recentlyPlayed: Set<UUID>,
        count: Int = batchSize,
        using generator: inout some RandomNumberGenerator
    ) -> [UUID] {
        let others = tracks.filter { $0.id != current?.id }
        let fresh = others.filter { !recentlyPlayed.contains($0.id) }
        let currentArtists = Set(current.map { TrackKey(title: "", artist: $0.artist).artists } ?? [])

        // Weighted random order: a song with weight 3 is three times as likely to come first.
        return (fresh.isEmpty ? others : fresh)
            .map { track -> (id: UUID, order: Double) in
                var weight = 1.0
                if track.isFavorite { weight *= 2 }
                if !currentArtists.isDisjoint(with: TrackKey(title: "", artist: track.artist).artists) { weight *= 3 }
                let random = Double.random(in: Double.leastNonzeroMagnitude..<1, using: &generator)
                return (track.id, -log(random) / weight)
            }
            .sorted { $0.order < $1.order }
            .prefix(count)
            .map(\.id)
    }
}
