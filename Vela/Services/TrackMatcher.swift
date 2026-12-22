import Foundation

/// Turns a title and artist into a key that is the same for the same song across sources.
///
/// Featured-artist credits move between the title and the artist field depending on the source,
/// so they are pulled out of the title and treated as artists. Words like "Live" or "Remix" stay,
/// because those are different recordings.
struct TrackKey: Hashable, Sendable {
    let title: String
    let artists: [String]

    init(title: String, artist: String) {
        let (mainTitle, featured) = Self.splitFeaturedArtists(from: title)
        self.title = Self.normalize(mainTitle)
        let names = Self.splitArtists(artist) + featured.flatMap(Self.splitArtists)
        self.artists = Set(names.map(Self.normalize).filter { !$0.isEmpty }).sorted()
    }

    static func normalize(_ text: String) -> String {
        let folded = text.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        // Apostrophes vanish ("don't" → "dont"); other punctuation separates words.
        let withoutApostrophes = folded.filter { !"'’‘`´".contains($0) }
        let words = withoutApostrophes
            .replacing("&", with: " and ")
            .split { !($0.isLetter || $0.isNumber) }
        guard !words.isEmpty else {
            // Titles such as "!!!" or "💸" have no letters. Comparing them as typed still works.
            return folded.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return words.joined(separator: " ")
    }

    static func titleWithoutFeaturedArtists(_ title: String) -> String {
        splitFeaturedArtists(from: title).title.trimmingCharacters(in: .whitespaces)
    }

    private static func splitFeaturedArtists(from title: String) -> (title: String, featured: [String]) {
        var remaining = title
        var featured: [String] = []

        // "(feat. X)" or "[ft. X]" anywhere in the title.
        let bracketed = /(?i)[\(\[]\s*(?:feat\.?|ft\.?|featuring)\s+([^\)\]]+)[\)\]]/
        while let match = remaining.firstMatch(of: bracketed) {
            featured.append(String(match.1))
            remaining.replaceSubrange(match.range, with: " ")
        }

        // "Song feat. X" with no brackets, always at the end.
        let trailing = /(?i)\s+(?:feat\.?|ft\.?|featuring)\s+(.+)$/
        if let match = remaining.firstMatch(of: trailing) {
            featured.append(String(match.1))
            remaining.replaceSubrange(match.range, with: "")
        }
        return (remaining, featured)
    }

    static func splitArtists(_ artist: String) -> [String] {
        let separators = /(?i)\s*(?:,|&|;|\/|\s+and\s+|\s+x\s+|\s+feat\.?\s+|\s+ft\.?\s+|\s+featuring\s+)\s*/
        return artist.split(separator: separators).map(String.init)
    }
}

/// Finds an existing track that is the same song as an incoming one.
struct TrackMatcher: Sendable {
    /// How far apart two known durations can be before a title match is treated as a different
    /// recording. Encoders add padding, so exact equality would miss real matches.
    static let durationTolerance: TimeInterval = 5

    private struct SourceKey: Hashable {
        let source: TrackSource
        let id: String
    }

    private var byContentHash: [String: UUID] = [:]
    private var bySourceID: [SourceKey: UUID] = [:]
    private var byKey: [TrackKey: [(id: UUID, duration: TimeInterval)]] = [:]

    init(tracks: some Sequence<Track>) {
        for track in tracks { insert(track) }
    }

    mutating func insert(_ track: Track) {
        if let hash = track.localFile?.contentHash {
            byContentHash[hash] = byContentHash[hash] ?? track.id
        }
        if let sourceID = track.origin.sourceTrackID {
            let key = SourceKey(source: track.origin.source, id: sourceID)
            bySourceID[key] = bySourceID[key] ?? track.id
        }
        byKey[TrackKey(title: track.title, artist: track.artist), default: []]
            .append((track.id, track.duration))
    }

    /// Matches a list entry from a link import: exact source ID first, then title and artist.
    func match(origin: TrackOrigin, title: String, artist: String) -> UUID? {
        if let sourceID = origin.sourceTrackID,
           let id = bySourceID[SourceKey(source: origin.source, id: sourceID)] {
            return id
        }
        return byKey[TrackKey(title: title, artist: artist)]?.first?.id
    }

    /// Matches an audio file: identical bytes first, then title and artist with a duration check,
    /// so a live version is never attached to the studio recording.
    func match(contentHash: String, title: String, artist: String, duration: TimeInterval) -> UUID? {
        if let id = byContentHash[contentHash] { return id }
        let key = TrackKey(title: title, artist: artist)
        // Untagged files are often all called "Track 01", so a title alone is not enough.
        guard !key.artists.isEmpty, let candidates = byKey[key] else { return nil }
        return candidates.first { candidate in
            candidate.duration <= 0 || duration <= 0
                || abs(candidate.duration - duration) <= Self.durationTolerance
        }?.id
    }
}
