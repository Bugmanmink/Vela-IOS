import Foundation
import Testing
@testable import Vela

struct PlaylistSummaryTests {
    @Test(arguments: [
        (0, 0, "No songs"),
        (1, 200, "1 song · 3 min"),
        (12, 2580, "12 songs · 43 min"),
        (2, 0, "2 songs"),
        (1, 5, "1 song · 1 min"),
        (20, 3600, "20 songs · 1 hr"),
        (30, 7380, "30 songs · 2 hr 3 min"),
        (3, .nan, "3 songs"),
    ] as [(Int, TimeInterval, String)])
    func text(count: Int, duration: TimeInterval, expected: String) {
        #expect(PlaylistSummary.text(songCount: count, duration: duration) == expected)
    }
}

struct EmojiInputTests {
    @Test(arguments: [
        ("😴", "😴"),
        ("😴💸", "💸"),
        ("chill 😴", "😴"),
        ("👨‍👩‍👧‍👦", "👨‍👩‍👧‍👦"),
        ("🇬🇧", "🇬🇧"),
        ("❤️", "❤️"),
        ("abc", nil),
        ("123#", nil),
        ("", nil),
    ] as [(String, String?)])
    func keepsTheLastEmoji(text: String, expected: String?) {
        #expect(EmojiInput.lastEmoji(in: text) == expected)
    }
}

struct M3UPlaylistTests {
    @Test func writesOneEntryPerSong() {
        let text = M3UPlaylist.text(name: "chill 😴", entries: [
            .init(fileName: "01 A - One.mp3", title: "One", artist: "A", duration: 61.6),
            .init(fileName: "02 Two.flac", title: "Two\nLines", artist: "", duration: 0),
        ])
        #expect(text == """
        #EXTM3U
        #PLAYLIST:chill 😴
        #EXTINF:62,A - One
        01 A - One.mp3
        #EXTINF:-1,Two Lines
        02 Two.flac

        """)
    }

    @Test func numbersKeepTheOrder() {
        func name(_ position: Int, of total: Int) -> String {
            M3UPlaylist.fileName(position: position, total: total, title: "T/1", artist: "A", fileExtension: "mp3")
        }
        #expect(name(3, of: 9) == "03 A - T 1.mp3")
        #expect(name(3, of: 120) == "003 A - T 1.mp3")
        #expect(name(120, of: 120) == "120 A - T 1.mp3")
    }
}

struct PlaylistRepairTests {
    @Test func droppingUnknownSongsKeepsTheOrderAndDate() {
        let ids = (0..<3).map { _ in UUID() }
        let date = Date(timeIntervalSince1970: 1_000)
        var playlist = Playlist(name: "Mix", trackIDs: ids, createdAt: date)
        playlist.keepOnly([ids[2], ids[0]])
        #expect(playlist.trackIDs == [ids[0], ids[2]])
        #expect(playlist.updatedAt == date)
    }
}
