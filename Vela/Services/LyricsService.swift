import Foundation

enum LyricsError: LocalizedError, Equatable {
    case offline
    case busy
    case serverProblem

    var errorDescription: String? {
        switch self {
        case .offline: "Vela couldn't reach the lyrics service. Check your connection."
        case .busy: "The lyrics service is busy. Try again in a minute."
        case .serverProblem: "The lyrics service isn't working right now."
        }
    }
}

/// What a lookup returned, saved so each song is only looked up once.
struct StoredLyrics: Codable, Equatable, Sendable {
    var fetchedAt: Date
    var isInstrumental = false
    var plainLyrics: String?
    var syncedLyrics: String?
    /// Kept only when it has real word timings.
    var lyricsfile: String?

    init(fetchedAt: Date, record: LyricsRecord?) {
        self.fetchedAt = fetchedAt
        guard let record else { return }
        isInstrumental = record.instrumental ?? false
        plainLyrics = record.plainLyrics
        syncedLyrics = record.syncedLyrics
        lyricsfile = record.hasWordSync == true ? record.lyricsfile : nil
    }

    var lyrics: Lyrics? {
        if let synced = lyricsfile.flatMap(LyricsfileParser.parse) ?? syncedLyrics.flatMap(LRCParser.parse) {
            return .synced(synced)
        }
        if let plain = plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines), !plain.isEmpty {
            return .plain(plain)
        }
        return isInstrumental ? .instrumental : nil
    }
}

/// Finds lyrics: inside the audio file first, then saved ones, then online.
actor LyricsService {
    struct Response: Sendable {
        var status: Int
        var body: Data
        /// How long the server asked Vela to wait, in seconds.
        var retryAfter: TimeInterval?
    }

    typealias Fetch = @Sendable (URL) async throws -> Response
    typealias ReadEmbedded = @Sendable (URL) async -> String?

    /// Lyrics are added to the service all the time, so "not found" is only believed for a week.
    private static let missingLifetime: TimeInterval = 7 * 24 * 60 * 60

    private let locations: LibraryLocations
    private let fetch: Fetch
    private let readEmbedded: ReadEmbedded
    private let now: @Sendable () -> Date
    private var blockedUntil = Date.distantPast

    init(
        locations: LibraryLocations,
        fetch: @escaping Fetch,
        readEmbedded: @escaping ReadEmbedded,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.locations = locations
        self.fetch = fetch
        self.readEmbedded = readEmbedded
        self.now = now
    }

    /// Returns `nil` if there are no lyrics for this song.
    func lyrics(for track: Track) async throws -> FoundLyrics? {
        let embedded = await embeddedLyrics(for: track)
        if case .synced = embedded?.lyrics { return embedded }

        if let stored = storedLyrics(for: track) {
            if let lyrics = stored.lyrics { return FoundLyrics(lyrics: lyrics, source: .lrclib) }
            if now().timeIntervalSince(stored.fetchedAt) < Self.missingLifetime { return embedded }
        }

        do {
            let stored = StoredLyrics(fetchedAt: now(), record: try await lookUp(track))
            // Not being able to save only means looking it up again next time.
            try? save(stored, for: track)
            return stored.lyrics.map { FoundLyrics(lyrics: $0, source: .lrclib) } ?? embedded
        } catch {
            if let embedded, !(error is CancellationError) { return embedded }
            throw error
        }
    }

    private func embeddedLyrics(for track: Track) async -> FoundLyrics? {
        guard let file = track.localFile else { return nil }
        let text = await readEmbedded(locations.audioFile(named: file.fileName))
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return FoundLyrics(lyrics: LRCParser.parse(text).map(Lyrics.synced) ?? .plain(text), source: .audioFile)
    }

    // MARK: Looking up

    private func lookUp(_ track: Track) async throws -> LyricsRecord? {
        if let url = LRCLIB.lookupURL(for: track), let body = try await get(url) {
            let record = try decode(LyricsRecord.self, from: body)
            if StoredLyrics(fetchedAt: now(), record: record).lyrics != nil { return record }
        }
        guard let url = LRCLIB.searchURL(for: track), let body = try await get(url) else { return nil }
        return LRCLIB.bestMatch(in: try decode([LyricsRecord].self, from: body), for: track)
    }

    /// Returns `nil` when the service answers that it has nothing.
    private func get(_ url: URL) async throws -> Data? {
        guard now() >= blockedUntil else { throw LyricsError.busy }
        let response: Response
        do {
            response = try await fetch(url)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw LyricsError.offline
        }
        switch response.status {
        case 200:
            return response.body
        case 404:
            return nil
        case 429:
            // The service asks for a little extra on top of the time it gives.
            blockedUntil = now().addingTimeInterval((response.retryAfter ?? 60) * 1.3)
            throw LyricsError.busy
        default:
            throw LyricsError.serverProblem
        }
    }

    private func decode<Value: Decodable>(_ type: Value.Type, from body: Data) throws -> Value {
        do {
            return try JSONDecoder().decode(type, from: body)
        } catch {
            throw LyricsError.serverProblem
        }
    }

    // MARK: Saving

    private func storedLyrics(for track: Track) -> StoredLyrics? {
        guard let data = try? Data(contentsOf: locations.lyricsFile(for: track.id)) else { return nil }
        return try? JSONDecoder().decode(StoredLyrics.self, from: data)
    }

    private func save(_ stored: StoredLyrics, for track: Track) throws {
        try FileManager.default.createDirectory(at: locations.lyricsDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(stored).write(to: locations.lyricsFile(for: track.id), options: .atomic)
    }
}
