import Foundation

/// One set of lyrics as LRCLIB returns it.
struct LyricsRecord: Decodable, Equatable, Sendable {
    var trackName: String
    var artistName: String
    var duration: Double?
    var instrumental: Bool?
    var hasWordSync: Bool?
    var plainLyrics: String?
    var syncedLyrics: String?
    var lyricsfile: String?
}

/// Addresses and matching rules for LRCLIB, a free lyrics service that needs no account.
enum LRCLIB {
    /// The exact lookup. It needs an artist, and only answers if the length is nearly the same.
    static func lookupURL(for track: Track) -> URL? {
        guard !track.artist.isEmpty else { return nil }
        var query = [("track_name", track.title), ("artist_name", track.artist)]
        if let album = track.albumTitle, !album.isEmpty { query.append(("album_name", album)) }
        if (1...3600).contains(track.duration) {
            query.append(("duration", String(Int(track.duration.rounded()))))
        }
        return url(path: "/api/get", query: query)
    }

    /// The wider search, used when the exact lookup finds nothing.
    static func searchURL(for track: Track) -> URL? {
        let title = TrackKey.titleWithoutFeaturedArtists(track.title)
        guard !title.isEmpty else { return nil }
        var query = [("track_name", title)]
        if let artist = TrackKey.splitArtists(track.artist).first { query.append(("artist_name", artist)) }
        return url(path: "/api/search", query: query)
    }

    private static func url(path: String, query: [(String, String)]) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "lrclib.net"
        components.path = path
        components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        // URLComponents leaves "+" alone, but servers read it as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacing("+", with: "%2B")
        return components.url
    }

    /// The best of several search results, or `nil` if none is clearly this song.
    ///
    /// Synced lyrics have to match the recording's length closely, or every line would be early or
    /// late. Plain lyrics only have to be for the same song.
    static func bestMatch(in records: [LyricsRecord], for track: Track) -> LyricsRecord? {
        let wanted = TrackKey(title: track.title, artist: track.artist)
        var best: (record: LyricsRecord, score: Double)?

        for var record in records {
            let key = TrackKey(title: record.trackName, artist: record.artistName)
            guard key.title == wanted.title else { continue }
            guard wanted.artists.isEmpty || !Set(key.artists).isDisjoint(with: wanted.artists) else { continue }

            let difference = track.duration > 0 ? record.duration.map { abs($0 - track.duration) } : nil
            let fitsTiming = difference.map { $0 <= 3 } ?? false
            if !fitsTiming {
                // Without an artist, the length is the only evidence that this is the right song.
                guard !wanted.artists.isEmpty else { continue }
                record.syncedLyrics = nil
                record.lyricsfile = nil
                record.hasWordSync = false
                record.instrumental = false
            }

            let hasSynced = !(record.syncedLyrics ?? "").isEmpty
            let hasPlain = !(record.plainLyrics ?? "").isEmpty
            var score: Double
            if hasSynced {
                score = record.hasWordSync == true ? 4 : 3
            } else if hasPlain {
                score = 2
            } else if record.instrumental == true {
                score = 1
            } else {
                continue
            }
            score -= min(difference ?? 10, 100) / 1000
            if score > (best?.score ?? 0) { best = (record, score) }
        }
        return best?.record
    }
}
