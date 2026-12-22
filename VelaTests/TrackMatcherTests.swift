import Foundation
import Testing
@testable import Vela

struct TrackKeyTests {
    @Test(arguments: [
        ("Héartbeat", "Childish Gambino", "heartbeat", "CHILDISH GAMBINO"),
        ("Dior", "MK & CHRYSTAL", "Dior", "MK, Chrystal"),
        ("Song (feat. Guest)", "Artist", "Song", "Artist & Guest"),
        ("Song [ft. Guest]", "Artist", "Song", "Artist, Guest"),
        ("Song feat. Guest", "Artist", "Song", "Artist x Guest"),
        ("Don't Stop", "Band", "Don’t Stop", "Band"),
        ("Rock & Roll", "Band", "Rock and Roll", "Band"),
    ])
    func sameSong(title1: String, artist1: String, title2: String, artist2: String) {
        #expect(TrackKey(title: title1, artist: artist1) == TrackKey(title: title2, artist: artist2))
    }

    @Test(arguments: [
        ("Song", "Song (Live)"),
        ("Song", "Song (Remix)"),
        ("💸", "😴"),
        ("Closer", "Closure"),
    ])
    func differentSongs(first: String, second: String) {
        #expect(TrackKey(title: first, artist: "Artist") != TrackKey(title: second, artist: "Artist"))
    }

    @Test func artistNamesContainingSeparatorLettersStayWhole() {
        #expect(TrackKey(title: "Song", artist: "Alexander").artists == ["alexander"])
        #expect(TrackKey(title: "Song", artist: "Charli xcx").artists == ["charli xcx"])
    }
}

struct TrackMatcherTests {
    private func track(
        _ title: String,
        artist: String = "Artist",
        duration: TimeInterval = 200,
        origin: TrackOrigin = .localFile,
        hash: String? = nil
    ) -> Track {
        Track(
            title: title,
            artist: artist,
            duration: duration,
            origin: origin,
            localFile: hash.map {
                LocalAudioFile(fileName: "a.mp3", byteCount: 1, contentHash: $0, format: .init(codec: .mp3))
            }
        )
    }

    @Test func sourceIDWinsOverTitle() {
        let origin = TrackOrigin(source: .appleMusic, sourceTrackID: "42")
        let renamed = track("Old Title", origin: origin)
        let sameTitle = track("New Title")
        let matcher = TrackMatcher(tracks: [sameTitle, renamed])
        #expect(matcher.match(origin: origin, title: "New Title", artist: "Artist") == renamed.id)
    }

    @Test func sameIDFromAnotherSourceIsNotAMatch() {
        let matcher = TrackMatcher(tracks: [track("A", origin: .init(source: .appleMusic, sourceTrackID: "42"))])
        let other = TrackOrigin(source: .soundCloud, sourceTrackID: "42")
        #expect(matcher.match(origin: other, title: "B", artist: "Artist") == nil)
    }

    @Test func identicalBytesMatchEvenWithDifferentTags() {
        let existing = track("A", hash: "abc")
        let matcher = TrackMatcher(tracks: [existing])
        #expect(matcher.match(contentHash: "abc", title: "Z", artist: "", duration: 0) == existing.id)
    }

    @Test func durationSeparatesRecordings() {
        let studio = track("Song", duration: 200)
        let matcher = TrackMatcher(tracks: [studio])
        #expect(matcher.match(contentHash: "x", title: "Song", artist: "Artist", duration: 203) == studio.id)
        #expect(matcher.match(contentHash: "x", title: "Song", artist: "Artist", duration: 320) == nil)
        #expect(matcher.match(contentHash: "x", title: "Song", artist: "Artist", duration: 0) == studio.id)
    }

    @Test func untaggedFilesAreNotMergedByTitle() {
        let matcher = TrackMatcher(tracks: [track("Track 01", artist: "", hash: "abc")])
        #expect(matcher.match(contentHash: "def", title: "Track 01", artist: "", duration: 200) == nil)
    }
}
