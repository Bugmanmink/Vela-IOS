import Foundation

/// Tags, format and cover art read straight from a FLAC file's header.
///
/// AVFoundation plays FLAC but does not reliably expose its tags, so Vela reads them itself.
/// Every length in the file is checked before use, because the file could be truncated or hostile.
struct FLACMetadata: Equatable, Sendable {
    private(set) var sampleRate: Double?
    private(set) var bitDepth: Int?
    private(set) var duration: TimeInterval?
    private(set) var artwork: Data?
    /// Keys are uppercased, because Vorbis comment names are case-insensitive.
    private(set) var comments: [String: [String]] = [:]

    var title: String? { joinedComment("TITLE") }
    var artist: String? { joinedComment("ARTIST") ?? joinedComment("ALBUMARTIST") }
    var albumTitle: String? { joinedComment("ALBUM") }
    var lyrics: String? {
        ["SYNCEDLYRICS", "LYRICS", "UNSYNCEDLYRICS"].lazy.compactMap { comments[$0]?.first }.first
    }
    var isExplicit: Bool {
        comments["ITUNESADVISORY"]?.first == "1" || comments["EXPLICIT"]?.first == "1"
    }

    private func joinedComment(_ name: String) -> String? {
        guard let values = comments[name] else { return nil }
        let present = values
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return present.isEmpty ? nil : present.joined(separator: ", ")
    }

    private enum BlockType: UInt8 {
        case streamInfo = 0
        case vorbisComment = 4
        case picture = 6
    }

    /// Returns `nil` if the file is not FLAC.
    static func read(from url: URL) throws -> FLACMetadata? {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        try skipID3Tag(in: handle)
        guard try handle.read(upToCount: 4) == Data("fLaC".utf8) else { return nil }

        var metadata = FLACMetadata()
        var frontCoverFound = false
        while let header = try handle.read(upToCount: 4), header.count == 4 {
            let bytes = [UInt8](header)
            let isLast = bytes[0] & 0x80 != 0
            let length = Int(bytes[1]) << 16 | Int(bytes[2]) << 8 | Int(bytes[3])

            if let type = BlockType(rawValue: bytes[0] & 0x7F) {
                guard let block = try handle.read(upToCount: length), block.count == length else { break }
                var reader = ByteReader(block)
                switch type {
                case .streamInfo:
                    metadata.readStreamInfo(&reader)
                case .vorbisComment:
                    metadata.readComments(&reader)
                case .picture:
                    if !frontCoverFound, let picture = readPicture(&reader) {
                        frontCoverFound = picture.isFrontCover
                        if metadata.artwork == nil || picture.isFrontCover {
                            metadata.artwork = picture.data
                        }
                    }
                }
            } else {
                try handle.seek(toOffset: handle.offset() + UInt64(length))
            }
            if isLast { break }
        }
        return metadata
    }

    /// Some taggers put an ID3 tag in front of the FLAC data.
    private static func skipID3Tag(in handle: FileHandle) throws {
        guard let start = try handle.read(upToCount: 10), start.count == 10, start.prefix(3) == Data("ID3".utf8) else {
            try handle.seek(toOffset: 0)
            return
        }
        let size = start.suffix(4).reduce(0) { $0 << 7 | UInt64($1 & 0x7F) }
        try handle.seek(toOffset: 10 + size)
    }

    private mutating func readStreamInfo(_ reader: inout ByteReader) {
        // Block sizes and frame sizes come first and aren't needed.
        guard reader.skip(10), let packed = reader.readBigEndian(byteCount: 8) else { return }
        let rate = Double(packed >> 44)
        let sampleCount = Double(packed & 0xF_FFFF_FFFF)
        bitDepth = Int(packed >> 36 & 0x1F) + 1
        guard rate > 0 else { return }
        sampleRate = rate
        if sampleCount > 0 { duration = sampleCount / rate }
    }

    private mutating func readComments(_ reader: inout ByteReader) {
        guard let vendorLength = reader.readLittleEndian32(), reader.skip(vendorLength),
              let count = reader.readLittleEndian32()
        else { return }
        for _ in 0..<count {
            guard let length = reader.readLittleEndian32(), let data = reader.read(length) else { return }
            let comment = String(decoding: data, as: UTF8.self)
            guard let separator = comment.firstIndex(of: "=") else { continue }
            let name = comment[..<separator].uppercased()
            comments[name, default: []].append(String(comment[comment.index(after: separator)...]))
        }
    }

    private static func readPicture(_ reader: inout ByteReader) -> (data: Data, isFrontCover: Bool)? {
        guard let kind = reader.readBigEndian(byteCount: 4),
              let typeLength = reader.readBigEndian(byteCount: 4), reader.skip(Int(typeLength)),
              let descriptionLength = reader.readBigEndian(byteCount: 4), reader.skip(Int(descriptionLength)),
              reader.skip(16), // width, height, color depth, palette size
              let dataLength = reader.readBigEndian(byteCount: 4),
              let data = reader.read(Int(dataLength)), !data.isEmpty
        else { return nil }
        return (data, kind == 3)
    }
}

/// Reads through a block of bytes without ever going past its end.
private struct ByteReader {
    private let bytes: Data
    private var offset = 0

    init(_ data: Data) {
        // A copy starts at index 0, which a slice might not.
        bytes = Data(data)
    }

    private var remaining: Int { bytes.count - offset }

    mutating func skip(_ count: Int) -> Bool {
        guard count >= 0, count <= remaining else { return false }
        offset += count
        return true
    }

    mutating func read(_ count: Int) -> Data? {
        guard count >= 0, count <= remaining else { return nil }
        defer { offset += count }
        return bytes.subdata(in: offset..<(offset + count))
    }

    mutating func readBigEndian(byteCount: Int) -> UInt64? {
        read(byteCount)?.reduce(0) { $0 << 8 | UInt64($1) }
    }

    mutating func readLittleEndian32() -> Int? {
        read(4)?.reversed().reduce(0) { $0 << 8 | Int($1) }
    }
}
