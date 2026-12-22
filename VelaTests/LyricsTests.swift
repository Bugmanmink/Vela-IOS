import Foundation
import Testing
@testable import Vela

// The lyrics in these tests are made up for this project.

struct LRCParserTests {
    private func texts(_ lyrics: SyncedLyrics?) -> [String] { lyrics?.lines.map(\.text) ?? [] }

    @Test func readsLinesInTimeOrder() throws {
        let lyrics = try #require(LRCParser.parse("""
        [ar:Someone]
        [ti:Something]
        [00:03.50]Second line
        [00:01.00]First line
        [1:02:250]Last line
        """))
        #expect(texts(lyrics) == ["First line", "Second line", "Last line"])
        #expect(lyrics.lines.map(\.start) == [1, 3.5, 62.25])
        #expect(lyrics.lines[0].end == 3.5)
    }

    @Test func repeatedLinesAppearEachTime() {
        let lyrics = LRCParser.parse("[00:01.00][00:09.00]Chorus\n[00:05.00]Verse")
        #expect(texts(lyrics) == ["Chorus", "Verse", "Chorus"])
    }

    @Test func aPositiveOffsetMakesLyricsEarlier() {
        #expect(LRCParser.parse("[offset:+500]\n[00:02.00]Hi")?.lines.first?.start == 1.5)
        #expect(LRCParser.parse("[offset:-500]\n[00:02.00]Hi")?.lines.first?.start == 2.5)
        #expect(LRCParser.parse("[offset:5000]\n[00:02.00]Hi")?.lines.first?.start == 0)
    }

    @Test func realWordTimesAreUsed() throws {
        let line = try #require(LRCParser.parse(
            "[00:01.00]<00:01.00>Sail <00:01.80>away <00:02.40>\n[00:04.00]Next"
        )?.lines.first)
        #expect(line.text == "Sail away")
        #expect(line.words.map(\.start) == [1, 1.8])
        #expect(line.words[0].end <= 1.8)
    }

    @Test(arguments: ["", "Just words\nand more words", "[Chorus]\nLa la", "[ar:Someone]", "[00:01.00]\n[00:05.00] ♪"])
    func textWithoutTimedWordsIsNotSynced(text: String) {
        #expect(LRCParser.parse(text) == nil)
    }

    @Test func bracketsInsideALineAreKept() {
        #expect(texts(LRCParser.parse("[00:01.00][Chorus] sing 1 < 2")) == ["[Chorus] sing 1 < 2"])
    }

    @Test func windowsLineEndingsWork() {
        #expect(texts(LRCParser.parse("[00:01.00]One\r\n[00:02.00]Two\r\n")) == ["One", "Two"])
    }
}

struct SyncedLyricsTests {
    private func lyrics(_ entries: [(TimeInterval, String)]) throws -> SyncedLyrics {
        try #require(SyncedLyrics(entries: entries.map { .init(start: $0.0, text: $0.1) }))
    }

    @Test func findsTheLineBeingSung() throws {
        let lyrics = try lyrics([(1, "A"), (3, "B"), (5, "C")])
        #expect(lyrics.lineIndex(at: 0.9) == nil)
        #expect(lyrics.lineIndex(at: 1) == 0)
        #expect(lyrics.lineIndex(at: 4.99) == 1)
        #expect(lyrics.lineIndex(at: 500) == 2)
    }

    @Test func longGapsBecomeBreaksAndShortOnesDisappear() throws {
        let lyrics = try lyrics([(12, "A"), (15, ""), (30, "B"), (32, ""), (33, "C"), (36, "")])
        #expect(lyrics.lines.map(\.text) == ["", "A", "", "B", "C"])
        #expect(lyrics.lines.map(\.isBreak) == [true, false, true, false, false])
        #expect(lyrics.lines.map(\.id) == [0, 1, 2, 3, 4])
        #expect(lyrics.lines[0].start == 0)
        #expect(lyrics.lines[2].end == 30)
    }

    @Test func estimatedWordsFillTheLineInOrder() throws {
        let line = try lyrics([(10, "a considerably longer word"), (12, "Next")]).lines[1]
        #expect(line.words.map(\.text).joined() == "a considerably longer word")
        #expect(line.words.first?.start == 10)
        #expect((line.words.last?.end ?? 99) <= 12.0001)
        #expect(zip(line.words, line.words.dropFirst()).allSatisfy { abs($0.end - $1.start) < 0.0001 })
        let lengths = line.words.map { $0.end - $0.start }
        #expect(lengths[1] > lengths[0])
    }

    @Test func aLongPauseAfterALineDoesNotStretchItsWords() throws {
        let line = try lyrics([(1, "Short line"), (60, "Next")]).lines[0]
        #expect((line.words.last?.end ?? 99) < 5)
    }

    @Test func wordProgressIsBounded() {
        let word = LyricWord(text: "a", start: 2, end: 4)
        #expect(word.progress(at: 0) == 0)
        #expect(word.progress(at: 3) == 0.5)
        #expect(word.progress(at: 9) == 1)
        #expect(LyricWord(text: "a", start: 2, end: 2).progress(at: 2) == 1)
    }
}

struct LyricsfileParserTests {
    @Test func readsWordTimingsInEitherFieldOrder() throws {
        let lyrics = try #require(LyricsfileParser.parse(#"""
        version: '1.0'

        metadata:
          title: 'Test: a song'
          duration_ms: 20000

        lines:
          - text: "It's a \"test\" line"
            words:
              - text: "It's "
                start_ms: 1000
              - text: 'a '
                start_ms: 1400
                end_ms: 1500
              - text: "\"test\" "
                start_ms: 1600
              - text: line
                start_ms: 2000
            start_ms: 1000
            end_ms: 2600
          - text: 'Don''t stop: go'
            start_ms: 3000
            end_ms: 4000
            words: []
        plain: |
          It's a "test" line
        """#))
        #expect(lyrics.lines.map(\.text) == ["It's a \"test\" line", "Don't stop: go"])
        #expect(lyrics.lines[0].words.map(\.start) == [1, 1.4, 1.6, 2])
        #expect(lyrics.lines[1].start == 3)
    }

    @Test func readsListsThatAreNotIndented() throws {
        let lyrics = try #require(LyricsfileParser.parse("""
        lines:
        - text: One two
          start_ms: 500
          words:
          - text: 'One '
            start_ms: 500
          - text: two
            start_ms: 900
        - text: Three
          start_ms: 2000
        """))
        #expect(lyrics.lines.map(\.text) == ["One two", "Three"])
        #expect(lyrics.lines[0].words.count == 2)
    }

    @Test(arguments: [
        "",
        "lines: []",
        "lines:\n  - text: |\n      Block\n    start_ms: 1",
        "lines:\n  - text: No start",
        "lines:\n  - start_ms: 1000",
        "lines:\n  - text: Wrapped\n      text here\n    start_ms: 1",
        "lines:\n  - text: Bad time\n    start_ms: soon",
        "not: yaml: at: all\n- - -",
    ])
    func anythingUnexpectedIsRefused(text: String) {
        #expect(LyricsfileParser.parse(text) == nil)
    }
}

struct LRCLIBTests {
    private func track(
        _ title: String = "Song", artist: String = "Artist", album: String? = nil, duration: TimeInterval = 200
    ) -> Track {
        Track(title: title, artist: artist, albumTitle: album, duration: duration, origin: .localFile)
    }

    private func record(
        _ title: String = "Song", artist: String = "Artist", duration: Double? = 200,
        synced: String? = nil, plain: String? = nil, words: Bool = false, instrumental: Bool = false
    ) -> LyricsRecord {
        LyricsRecord(
            trackName: title, artistName: artist, duration: duration, instrumental: instrumental,
            hasWordSync: words, plainLyrics: plain, syncedLyrics: synced, lyricsfile: nil
        )
    }

    @Test func addressesEscapeEverything() throws {
        let url = try #require(LRCLIB.lookupURL(for: track("A+B & C?", artist: "Ünï", album: "X/Y", duration: 199.6)))
        #expect(url.absoluteString == "https://lrclib.net/api/get?track_name=A%2BB%20%26%20C?&artist_name=%C3%9Cn%C3%AF&album_name=X/Y&duration=200")
    }

    @Test func lookupNeedsAnArtistAndASensibleLength() throws {
        #expect(LRCLIB.lookupURL(for: track(artist: "")) == nil)
        let url = try #require(LRCLIB.lookupURL(for: track(duration: 0)))
        #expect(!url.absoluteString.contains("duration"))
    }

    @Test func searchDropsFeaturedArtists() throws {
        let url = try #require(LRCLIB.searchURL(for: track("Song (feat. Guest)", artist: "One & Two")))
        #expect(url.absoluteString == "https://lrclib.net/api/search?track_name=Song&artist_name=One")
    }

    @Test func prefersWordsThenSyncedThenPlain() {
        let plain = record(plain: "p"), synced = record(synced: "s"), words = record(synced: "w", words: true)
        #expect(LRCLIB.bestMatch(in: [plain, words, synced], for: track())?.syncedLyrics == "w")
        #expect(LRCLIB.bestMatch(in: [plain, synced], for: track())?.syncedLyrics == "s")
        #expect(LRCLIB.bestMatch(in: [plain], for: track())?.plainLyrics == "p")
    }

    @Test func syncedLyricsFromAnotherVersionOnlyGiveTheirWords() throws {
        let match = try #require(LRCLIB.bestMatch(in: [record(duration: 260, synced: "s", plain: "p")], for: track()))
        #expect(match.syncedLyrics == nil)
        #expect(match.plainLyrics == "p")
    }

    @Test func otherSongsAreNeverUsed() {
        let others = [
            record("Song (Live)", synced: "s"), record("Other", synced: "s"),
            record(artist: "Someone Else", synced: "s"), record(),
        ]
        #expect(LRCLIB.bestMatch(in: others, for: track()) == nil)
        // With no artist to check, only the length can confirm it.
        #expect(LRCLIB.bestMatch(in: [record(duration: 260, plain: "p")], for: track(artist: "")) == nil)
        #expect(LRCLIB.bestMatch(in: [record(duration: 201, synced: "s")], for: track(artist: "")) != nil)
    }
}

/// Stands in for the internet, the audio file and the clock.
private actor FakeWorld {
    var responses: [LyricsService.Response]
    var requests: [URL] = []
    var isOffline = false

    init(_ responses: [LyricsService.Response]) { self.responses = responses }

    func fetch(_ url: URL) throws -> LyricsService.Response {
        requests.append(url)
        if isOffline { throw URLError(.notConnectedToInternet) }
        return responses.isEmpty ? .init(status: 404, body: Data()) : responses.removeFirst()
    }

    func setOffline(_ value: Bool) { isOffline = value }
}

private final class FakeClock: @unchecked Sendable {
    var date = Date(timeIntervalSince1970: 1_800_000_000)
}

struct LyricsServiceTests {
    private let track = Track(
        title: "Song", artist: "Artist", duration: 200, origin: .localFile,
        localFile: LocalAudioFile(fileName: "a.mp3", byteCount: 1, contentHash: "h", format: .init(codec: .mp3))
    )
    private let clock = FakeClock()
    private let locations: LibraryLocations = {
        let base = FileManager.default.temporaryDirectory.appending(path: "VelaLyrics-\(UUID().uuidString)")
        return LibraryLocations(root: base, staging: base.appending(path: "Staging"))
    }()

    private func service(_ world: FakeWorld, embedded: String? = nil) -> LyricsService {
        LyricsService(
            locations: locations,
            fetch: { try await world.fetch($0) },
            readEmbedded: { _ in embedded },
            now: { [clock] in clock.date }
        )
    }

    private func found(_ fields: String) -> LyricsService.Response {
        .init(status: 200, body: Data(#"{"id":1,"trackName":"Song","artistName":"Artist","duration":200,\#(fields)}"#.utf8))
    }

    private var synced: LyricsService.Response { found(#""syncedLyrics":"[00:01.00]Hello","plainLyrics":"Hello""#) }

    @Test func aSongIsOnlyLookedUpOnce() async throws {
        let world = FakeWorld([synced])
        let first = try await service(world).lyrics(for: track)
        guard case .synced(let lyrics) = first?.lyrics else {
            Issue.record("Expected synced lyrics")
            return
        }
        #expect(lyrics.lines.first?.text == "Hello")
        #expect(first?.source == .lrclib)
        #expect(try await service(world).lyrics(for: track) == first)
        #expect(await world.requests.count == 1)
    }

    @Test func syncedLyricsInTheFileNeedNoInternet() async throws {
        let world = FakeWorld([])
        let result = try await service(world, embedded: "[00:01.00]From file").lyrics(for: track)
        #expect(result?.source == .audioFile)
        #expect(await world.requests.isEmpty)
    }

    @Test func plainLyricsInTheFileAreTheFallback() async throws {
        let world = FakeWorld([])
        await world.setOffline(true)
        #expect(try await service(world, embedded: "Words").lyrics(for: track)?.lyrics == .plain("Words"))
        await world.setOffline(false)
        #expect(try await service(world, embedded: "Words").lyrics(for: track)?.lyrics == .plain("Words"))
    }

    @Test func missingLyricsAreCheckedAgainAfterAWeek() async throws {
        let world = FakeWorld([])
        #expect(try await service(world).lyrics(for: track) == nil)
        #expect(await world.requests.count == 2) // exact lookup, then search
        #expect(try await service(world).lyrics(for: track) == nil)
        #expect(await world.requests.count == 2)
        clock.date += 8 * 24 * 60 * 60
        #expect(try await service(world).lyrics(for: track) == nil)
        #expect(await world.requests.count == 4)
    }

    @Test func beingOfflineIsNotRememberedAsMissing() async throws {
        let world = FakeWorld([synced])
        await world.setOffline(true)
        await #expect(throws: LyricsError.offline) { try await service(world).lyrics(for: track) }
        await world.setOffline(false)
        #expect(try await service(world).lyrics(for: track) != nil)
    }

    @Test func waitsWhenTheServiceSaysTo() async throws {
        let world = FakeWorld([.init(status: 429, body: Data(), retryAfter: 100), synced])
        let service = service(world)
        await #expect(throws: LyricsError.busy) { try await service.lyrics(for: track) }
        clock.date += 101
        await #expect(throws: LyricsError.busy) { try await service.lyrics(for: track) }
        #expect(await world.requests.count == 1)
        clock.date += 30
        #expect(try await service.lyrics(for: track) != nil)
    }

    @Test func brokenAnswersAreReported() async throws {
        let world = FakeWorld([.init(status: 200, body: Data("<html>".utf8))])
        await #expect(throws: LyricsError.serverProblem) { try await service(world).lyrics(for: track) }
    }

    @Test func instrumentalSongsSaySo() async throws {
        let world = FakeWorld([found(#""instrumental":true,"syncedLyrics":null,"plainLyrics":null"#)])
        #expect(try await service(world).lyrics(for: track)?.lyrics == .instrumental)
    }

    @Test func wordTimingsAreUsedWhenTheyCanBeRead() async throws {
        let file = #"lines:\n  - text: Hello there\n    start_ms: 1000\n    words:\n      - text: 'Hello '\n        start_ms: 1000\n      - text: there\n        start_ms: 1700"#
        let world = FakeWorld([found(#""hasWordSync":true,"syncedLyrics":"[00:01.00]Hello there","lyricsfile":"\#(file)""#)])
        guard case .synced(let lyrics) = try await service(world).lyrics(for: track)?.lyrics else {
            Issue.record("Expected synced lyrics")
            return
        }
        #expect(lyrics.lines.first?.words.map(\.start) == [1, 1.7])
    }
}
