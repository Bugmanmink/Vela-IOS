import Foundation
import Testing
@testable import Vela

struct FileNameParserTests {
    @Test(arguments: [
        ("Artist - Title.mp3", "Title", "Artist"),
        ("03 - Artist - Title.mp3", "Title", "Artist"),
        ("Artist - Title - Remix.flac", "Title - Remix", "Artist"),
        ("Some_Artist - Some_Title.wav", "Some Title", "Some Artist"),
        ("03. Title.m4a", "Title", nil),
        ("03 Title.m4a", "Title", nil),
        ("7 Rings.mp3", "7 Rings", nil),
        ("99 Problems.mp3", "99 Problems", nil),
        ("1999.mp3", "1999", nil),
        (".mp3", ".mp3", nil),
    ] as [(String, String, String?)])
    func parses(fileName: String, title: String, artist: String?) {
        #expect(FileNameParser.parse(fileName: fileName) == .init(title: title, artist: artist))
    }

    @Test func storedNamesAreSafeAndShort() {
        let name = FileNameParser.storedFileName(
            title: "../A/B: C", artist: "X", contentHash: "0123456789abcdef", fileExtension: "FLAC"
        )
        #expect(name == "X - .. A B C [01234567].flac")

        let long = FileNameParser.storedFileName(
            title: String(repeating: "👨‍👩‍👧‍👦", count: 100), artist: "", contentHash: "0123456789", fileExtension: "mp3"
        )
        #expect(long.utf8.count <= 255)
        #expect(FileNameParser.storedFileName(title: "...", artist: "", contentHash: "0123456789", fileExtension: "mp3") == "Audio [01234567].mp3")
    }
}

struct FLACMetadataTests {
    private func bigEndian(_ value: Int, bytes: Int) -> Data {
        Data((0..<bytes).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) })
    }

    private func littleEndian(_ value: Int) -> Data {
        Data((0..<4).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) })
    }

    private func block(_ type: UInt8, _ body: Data, isLast: Bool = false) -> Data {
        Data([type | (isLast ? 0x80 : 0)]) + bigEndian(body.count, bytes: 3) + body
    }

    /// 96 kHz, 24-bit, stereo, two seconds.
    private var streamInfo: Data {
        let packed = 96_000 << 44 | 1 << 41 | 23 << 36 | 192_000
        return block(0, Data(count: 10) + bigEndian(packed, bytes: 8) + Data(count: 16))
    }

    private func comments(_ values: [String]) -> Data {
        var body = littleEndian(4) + Data("test".utf8) + littleEndian(values.count)
        for value in values { body += littleEndian(value.utf8.count) + Data(value.utf8) }
        return block(4, body)
    }

    private func picture(kind: Int, _ data: Data, isLast: Bool = false) -> Data {
        let mime = Data("image/png".utf8)
        let body = bigEndian(kind, bytes: 4) + bigEndian(mime.count, bytes: 4) + mime
            + bigEndian(0, bytes: 4) + Data(count: 16) + bigEndian(data.count, bytes: 4) + data
        return block(6, body, isLast: isLast)
    }

    private func read(_ data: Data) throws -> FLACMetadata? {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).flac")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try FLACMetadata.read(from: url)
    }

    @Test func readsFormatTagsAndTheFrontCover() throws {
        let back = Data([1, 1, 1])
        let front = Data([2, 2, 2])
        let padding = block(1, Data(count: 50))
        let file = Data("fLaC".utf8) + streamInfo + padding
            + comments(["TITLE=Nikes", "artist=A", "ARTIST=B", "Album=Blond", "ITUNESADVISORY=1", "nonsense"])
            + picture(kind: 4, back) + picture(kind: 3, front, isLast: true) + Data(count: 20)
        let metadata = try #require(try read(file))
        #expect(metadata.sampleRate == 96_000)
        #expect(metadata.bitDepth == 24)
        #expect(metadata.duration == 2)
        #expect(metadata.title == "Nikes")
        #expect(metadata.artist == "A, B")
        #expect(metadata.albumTitle == "Blond")
        #expect(metadata.isExplicit)
        #expect(metadata.artwork == front)
    }

    @Test func skipsALeadingID3Tag() throws {
        let tag = Data("ID3".utf8) + Data([4, 0, 0, 0, 0, 1, 2]) + Data(count: 130)
        let metadata = try #require(try read(tag + Data("fLaC".utf8) + streamInfo + comments(["TITLE=T"])))
        #expect(metadata.title == "T")
    }

    @Test func otherFilesAreNotFLAC() throws {
        #expect(try read(Data("RIFF....WAVE".utf8)) == nil)
        #expect(try read(Data()) == nil)
    }

    @Test func everyTruncationIsHandled() throws {
        let file = Data("fLaC".utf8) + streamInfo + comments(["TITLE=T"]) + picture(kind: 3, Data([9]), isLast: true)
        for length in 0..<file.count { _ = try read(file.prefix(length)) }
    }

    @Test func impossibleLengthsAreHandled() throws {
        let hugeComment = block(4, littleEndian(0) + littleEndian(1) + Data([0xFF, 0xFF, 0xFF, 0xFF]))
        let metadata = try #require(try read(Data("fLaC".utf8) + streamInfo + hugeComment))
        #expect(metadata.title == nil)
        #expect(metadata.bitDepth == 24)
    }
}

struct FormatTests {
    @Test func onlyLosslessCodecsGetTheBadge() {
        #expect(AudioFormatInfo(codec: .flac).isLossless)
        #expect(AudioFormatInfo(codec: .alac).isLossless)
        #expect(!AudioFormatInfo(codec: .aac, sampleRate: 96_000, bitDepth: 24).isLossless)
        #expect(!AudioFormatInfo(codec: .unknown).isLossless)
    }

    @Test func formatSummaries() {
        #expect(AudioFormatInfo(codec: .flac, sampleRate: 96_000, bitDepth: 24).summary == "FLAC · 24-bit · 96 kHz")
        #expect(AudioFormatInfo(codec: .mp3, sampleRate: 44_100, bitDepth: 16).summary == "MP3 · 44.1 kHz")
    }

    @Test(arguments: [(2.9, "0:02"), (240, "4:00"), (3723, "1:02:03"), (-4, "0:00"), (.nan, "0:00")] as [(Double, String)])
    func times(seconds: Double, expected: String) {
        #expect(PlaybackTime.string(from: seconds) == expected)
    }
}
