import Foundation

/// Where a track's *metadata* came from. This says nothing about whether audio is available;
/// see `Track.localFile` for that.
enum TrackSource: String, Codable, Sendable, CaseIterable {
    case localFile
    case appleMusic
    case soundCloud
    case server

    var displayName: String {
        switch self {
        case .localFile: "Imported file"
        case .appleMusic: "Apple Music"
        case .soundCloud: "SoundCloud"
        case .server: "Your server"
        }
    }
}

struct TrackOrigin: Codable, Hashable, Sendable {
    var source: TrackSource
    /// The identifier the source uses for this track. Used for exact matching on re-sync.
    var sourceTrackID: String?
    /// Public page for the track, used for "Open in…" links.
    var sourceURL: URL?

    init(source: TrackSource, sourceTrackID: String? = nil, sourceURL: URL? = nil) {
        self.source = source
        self.sourceTrackID = sourceTrackID
        self.sourceURL = sourceURL
    }

    static let localFile = TrackOrigin(source: .localFile)
}

/// Artwork is either a file in Vela's artwork folder, a remote image, or both once cached.
struct ArtworkReference: Codable, Hashable, Sendable {
    var fileName: String?
    var remoteURL: URL?

    init(fileName: String? = nil, remoteURL: URL? = nil) {
        self.fileName = fileName
        self.remoteURL = remoteURL
    }
}

enum AudioCodec: String, Codable, Sendable {
    case mp3
    case aac
    case alac
    case flac
    case pcm
    case unknown

    var isLossless: Bool {
        switch self {
        case .alac, .flac, .pcm: true
        case .mp3, .aac, .unknown: false
        }
    }

    var displayName: String {
        switch self {
        case .mp3: "MP3"
        case .aac: "AAC"
        case .alac: "ALAC"
        case .flac: "FLAC"
        case .pcm: "PCM"
        case .unknown: "Audio"
        }
    }
}

struct AudioFormatInfo: Codable, Hashable, Sendable {
    var codec: AudioCodec
    var sampleRate: Double?
    var bitDepth: Int?

    init(codec: AudioCodec, sampleRate: Double? = nil, bitDepth: Int? = nil) {
        self.codec = codec
        self.sampleRate = sampleRate
        self.bitDepth = bitDepth
    }

    /// Drives the Lossless badge, so it is true only when the file itself is lossless.
    var isLossless: Bool { codec.isLossless }

    /// For example "FLAC · 24-bit · 96 kHz".
    var summary: String {
        var parts = [codec.displayName]
        if isLossless, let bitDepth, bitDepth > 0 {
            parts.append("\(bitDepth)-bit")
        }
        if let sampleRate, sampleRate > 0 {
            let kilohertz = sampleRate / 1000
            let isWhole = kilohertz.rounded() == kilohertz
            parts.append(isWhole ? "\(Int(kilohertz)) kHz" : String(format: "%.1f kHz", kilohertz))
        }
        return parts.joined(separator: " · ")
    }
}

/// An audio file Vela owns. Only the file name is stored, because iOS can change the
/// app container's absolute path between launches and always does after a reinstall.
struct LocalAudioFile: Codable, Hashable, Sendable {
    var fileName: String
    var byteCount: Int64
    /// SHA-256 of the file's bytes, in lowercase hex. Lets a re-imported file find its old track.
    var contentHash: String
    var format: AudioFormatInfo
}

struct Track: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var title: String
    var artist: String
    var albumTitle: String?
    var duration: TimeInterval
    var isExplicit: Bool
    var isFavorite: Bool
    var artwork: ArtworkReference?
    var origin: TrackOrigin
    var localFile: LocalAudioFile?
    var addedAt: Date
    var lastPlayedAt: Date?
    var playCount: Int

    init(
        id: UUID = UUID(),
        title: String,
        artist: String,
        albumTitle: String? = nil,
        duration: TimeInterval = 0,
        isExplicit: Bool = false,
        isFavorite: Bool = false,
        artwork: ArtworkReference? = nil,
        origin: TrackOrigin,
        localFile: LocalAudioFile? = nil,
        addedAt: Date = Date(),
        lastPlayedAt: Date? = nil,
        playCount: Int = 0
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.albumTitle = albumTitle
        self.duration = duration
        self.isExplicit = isExplicit
        self.isFavorite = isFavorite
        self.artwork = artwork
        self.origin = origin
        self.localFile = localFile
        self.addedAt = addedAt
        self.lastPlayedAt = lastPlayedAt
        self.playCount = playCount
    }

    var isLossless: Bool { localFile?.format.isLossless ?? false }

    // Every field that could be missing from an older library or a hand-edited backup has a
    // default, so adding fields in later versions never makes an old file unreadable.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        artist = try container.decodeIfPresent(String.self, forKey: .artist) ?? ""
        albumTitle = try container.decodeIfPresent(String.self, forKey: .albumTitle)
        duration = try container.decodeIfPresent(TimeInterval.self, forKey: .duration) ?? 0
        isExplicit = try container.decodeIfPresent(Bool.self, forKey: .isExplicit) ?? false
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        artwork = try container.decodeIfPresent(ArtworkReference.self, forKey: .artwork)
        origin = try container.decodeIfPresent(TrackOrigin.self, forKey: .origin) ?? .localFile
        localFile = try container.decodeIfPresent(LocalAudioFile.self, forKey: .localFile)
        addedAt = try container.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
        lastPlayedAt = try container.decodeIfPresent(Date.self, forKey: .lastPlayedAt)
        playCount = try container.decodeIfPresent(Int.self, forKey: .playCount) ?? 0
    }
}
